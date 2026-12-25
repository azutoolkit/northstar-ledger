require "./spec_helper"
require "./support/office"

# The walks hold the rules. Here is what they cannot show: PostgreSQL, codes, time, and two people at once.
module Northstar::Specs
  START = Snapshot.from_json(JSON.parse(File.read("#{__DIR__}/fixtures/payment-walks.json"))["start"].to_json)

  # A sample company with payments under way. One person may release up to 1,500.00.
  private class Paying
    getter company = Company.new(START)

    # Without those whose bills would be missing here.
    def initialize
      {"run-agreed" => 2, "run-half" => 3}.each { |id, revision| post("/v1/payment-runs/#{id}/cancel", {revision: revision}, "elena")[0].should eq 200 }
    end

    # Bills that can be paid here, with what is owed on each.
    def payable : Array(Bill)
      Books.view(org_id) do |books|
        today = Dates.of(books.now)
        paid_at = books.vendor_accounts.select(&.status.confirmed?).map(&.vendor_id)
        JSON.parse(Books::SnapshotReader.read_all(org_id).to_json)["bills"].as_a
          .compact_map { |bill| books.bill(bill["id"].as_s) }
          .select { |bill| bill.due > 0 && bill.bill_date <= today && paid_at.includes?(bill.vendor_id) && !books.reserved_in(bill.id) }
      end
    end

    def org_id : Int64
      @company.org_id
    end

    def prepare(id : String, bill : Bill, amount : Cents = 100_i64, actor = "elena")
      post("/v1/payment-runs", {id: id, way: "FILE", payments: [{billId: bill.id, revision: bill.revision, amount: amount}]}, actor)
    end

    def release(id : String, revision = 1, actor = "elena")
      post("/v1/payment-runs/#{id}/release", {revision: revision}, actor)
    end

    def confirm(id : String, revision = 2, key = @company.next_key)
      on = Dates.of(Books.view(org_id, &.now)).to_s("%F")
      answer @company.send("/v1/payment-runs/#{id}/confirm", {revision: revision, on: on}, key: key)
    end

    def post(path : String, body, actor : String)
      answer @company.send(path, body, actor: actor)
    end

    def run(id : String) : PaymentRun
      Books.view(org_id, &.payment_run(id)).as(PaymentRun)
    end

    def problems : Array(String)
      Books::CheckService.problems(org_id)
    end

    private def answer(response : Azu::Testing::Response) : {Int32, JSON::Any}
      {response.status_code, JSON.parse(response.body)}
    end
  end

  # A real company whose owner uses an authenticator app, and may pay by file.
  private class Careful
    getter office = Office.new
    getter owner = Visitor.new
    getter secret : String = OneTimeCodes.new_secret

    def initialize
      @owner.sign_in(@office.email)
      TwoSteps::CreateService.new.call(@office.member(@owner.cookie), PASSWORD, @secret, code(-1))
      Books.change(@office.org_id) do |books|
        books.save_bank_file_settings(Samples::CreateService::BANK_FILE, by: @office.person_id)
        run = PaymentRun.new(
          id: "run", number: 1, way: PaymentWay::FILE, status: PaymentRunStatus::PREPARED, prepared_by: @office.person_id, prepared_at: books.now,
          released_at: nil, pay_on: nil, sent_on: nil, revision: 1,
        )
        books.add_payment_run(run)
      end
    end

    def code(drift = 0) : String
      OneTimeCodes.code_for(OneTimeCodes.decode(@secret), OneTimeCodes.step_at(Time.utc) + drift)
    end

    def release(code : String? = nil, revision = 1) : {Int32, String?}
      headers = {"X-Requested-With" => "northstar", "Idempotency-Key" => Random::Secure.hex(8)}
      headers["X-Northstar-Code"] = code if code
      status, body = @owner.send("/v1/payment-runs/run/release", {revision: revision}, headers: headers)
      {status, body["error"]?.try(&.["code"].as_s)}
    end

    def status : PaymentRunStatus
      Books.view(@office.org_id, &.payment_run("run")).as(PaymentRun).status
    end
  end

  describe "Paying several bills" do
    it "posts each bill once, however often it is said" do
      paying = Paying.new
      bill = paying.payable.first
      paying.prepare("once", bill)[0].should eq 200
      paying.release("once")[1]["run"]["status"].should eq "RELEASED"
      first = paying.confirm("once", key: "sent-once")
      first[0].should eq 200
      paying.confirm("once", key: "sent-once").should eq first
      paying.confirm("once", revision: 3)[0].should eq 422
      Books.view(paying.org_id, &.bill(bill.id)).as(Bill).paid.should eq bill.paid + 100
      paying.problems.should be_empty
    end

    it "lets one of two win who prepare the same bill at once" do
      paying = Paying.new
      bill = paying.payable.first
      answers = Channel(Int32).new
      %w[left right].each { |id| spawn { answers.send paying.prepare(id, bill)[0] } }
      Array.new(2) { answers.receive }.sort!.should eq [200, 422]
    end

    it "counts what one person released within a day, and forgets it after" do
      paying = Paying.new
      small, large = paying.payable.select { |bill| bill.due >= 800_00 }.first(2)
      paying.prepare("first", small, 800_00)
      paying.prepare("second", large, 800_00)
      paying.release("first")[1]["run"]["status"].should eq "RELEASED"
      paying.release("second")[1]["run"]["status"].should eq "PREPARED"
      paying.post("/v1/payment-runs/second/cancel", {revision: 2}, "elena")[0].should eq 200
      sql "UPDATE organizations SET fixed_now = fixed_now + interval '25 hours' WHERE id = $1", paying.org_id
      paying.prepare("third", large, 800_00)
      paying.release("third")[1]["run"]["status"].should eq "RELEASED"
    end

    it "is not for a real company that has not set up how" do
      office, owner = Office.new, Visitor.new
      owner.sign_in(office.email)
      %w[FILE PLAID].each do |way|
        status, body = owner.command("/v1/payment-runs", {id: "early", way: way, payments: [] of String})
        {status, body["error"]["message"].as_s.includes?("set up") || body["error"]["message"].as_s.includes?("Set up")}.should eq({422, true})
      end
    end

    it "is matched by itself when the bank shows the file as one line, and a return waits for a person" do
      paying = Paying.new
      Books.change(paying.org_id) do |books|
        BankMatching.match(books, books.bank_line("bank-several").as(BankLine), ClearingMatch.new(["nothing"], accept_fee: false)).should be_false
        line = books.bank_line("bank-several").as(BankLine)
        only = Matching.exact(line, books.waiting_items, books.waiting_payouts, books).as(Array(ClearingItem))
        only.map(&.id).should eq paying.run("run-several").items.map(&.payment_id)
        BankMatching.match(books, line, ClearingMatch.new(only.map(&.id), accept_fee: false)).should be_true
        Matching.exact(books.bank_line("bank-back").as(BankLine), books.waiting_items, books.waiting_payouts, books).should be_nil
      end
      paying.problems.should be_empty
    end

    it "is held by PostgreSQL, whatever the program does" do
      paying = Paying.new
      org = paying.org_id
      open = paying.run("run-waiting").items.first
      refused_by("payment_is_fixed") { sql "INSERT INTO payment_run_items (org_id, run_id, bill_id, account_id, amount_cents, status) VALUES ($1, 'run-released', $2, $3, 1, 'OPEN')", org, open.bill_id, open.account_id }
      sql "INSERT INTO payment_runs (org_id, id, number, way, status, prepared_by, prepared_at, revision) VALUES ($1, 'twin', 999, 'FILE', 'PREPARED', 'elena', now(), 1)", org
      refused_by("bill_is_paid_once") { sql "INSERT INTO payment_run_items (org_id, run_id, bill_id, account_id, amount_cents, status) VALUES ($1, 'twin', $2, $3, 1, 'OPEN')", org, open.bill_id, open.account_id }
      # Nothing is released without somebody's yes, and nothing changes under it.
      refused_by("payment_is_fixed") { sql "UPDATE payment_runs SET status = 'RELEASED', released_at = now() WHERE org_id = $1 AND id = 'run-waiting'", org }
      refused_by("payment_is_fixed") { sql "UPDATE payment_run_items SET amount_cents = amount_cents + 1 WHERE org_id = $1 AND run_id = 'run-waiting'", org }
      refused_by("payment_is_fixed") { sql "UPDATE payment_runs SET pay_on = pay_on + 1 WHERE org_id = $1 AND id = 'run-released'", org }
      refused_by("payment_is_fixed") { sql "UPDATE payment_runs SET status = 'CANCELLED', sent_on = NULL WHERE org_id = $1 AND id = 'run-one'", org }
    end

    it "is found out when it does not agree with the books" do
      paying = Paying.new
      sent = paying.run("run-one").items.first
      sql "UPDATE bill_payments SET via = NULL WHERE org_id = $1 AND id = $2", paying.org_id, sent.payment_id
      paying.problems.should eq ["Payment run-one does not agree with what is in it"]
    end
  end

  describe "Releasing" do
    it "does not count the yes of somebody who may only look since" do
      paying = Paying.new
      sql "UPDATE organizations SET dual_approval_above_cents = 100 WHERE id = $1", paying.org_id
      paying.prepare("half", paying.payable.first, 200_i64)[0].should eq 200
      # Two are left when the first may only look.
      sql "INSERT INTO people (org_id, id, name, role, kind, access) VALUES ($1, 'third', 'Third Person', 'Bookkeeper', 'human', 'BOOKKEEPER')", paying.org_id
      first, second, third = Books.view(paying.org_id, &.people).select(&.approver?).map(&.id)
      paying.release("half", 1, first)[0].should eq 200
      paying.run("half").status.should eq PaymentRunStatus::PREPARED
      sql "UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = $2", paying.org_id, first
      paying.release("half", 2, second)[0].should eq 200
      paying.run("half").status.should eq PaymentRunStatus::PREPARED
      paying.release("half", 3, third)[0].should eq 200
      paying.run("half").status.should eq PaymentRunStatus::RELEASED
    end
  end

  describe "Releasing with an authenticator app" do
    it "takes a code that is new and right, and keeps none" do
      careful = Careful.new
      careful.release.should eq({401, "code_required"})
      careful.release("000000").should eq({401, "wrong_code"})
      careful.release(careful.code(-1)).should eq({401, "wrong_code"})
      careful.status.should eq PaymentRunStatus::PREPARED
      right = careful.code
      careful.release(right).should eq({200, nil})
      careful.status.should eq PaymentRunStatus::RELEASED
      kept = DATABASE.with_connection(&.query_one("SELECT string_agg(command::text || outcome::text, '') FROM commands WHERE org_id = $1", careful.office.org_id, as: String))
      kept.should_not contain right
    end

    it "keeps the code when the payment is refused for another reason" do
      careful = Careful.new
      right = careful.code
      careful.release(right, revision: 9).should eq({409, "stale"})
      careful.release(right).should eq({200, nil})
    end

    it "is not opened by guessing" do
      careful = Careful.new
      TwoSteps::CheckService::TRIES.times { careful.release("000000")[0].should eq 401 }
      careful.release(careful.code)[0].should eq 429
      careful.status.should eq PaymentRunStatus::PREPARED
    end

    it "does not forgive wrong codes because an old request is repeated" do
      careful = Careful.new
      headers = {"X-Requested-With" => "northstar", "Idempotency-Key" => "released-once", "X-Northstar-Code" => careful.code}
      again = -> { careful.owner.send("/v1/payment-runs/run/release", {revision: 1}, headers: headers)[0] }
      again.call.should eq 200
      (TwoSteps::CheckService::TRIES - 1).times { careful.release("000000")[0].should eq 409 }
      again.call.should eq 200
      careful.release("000000")[0].should eq 429
    end

    # Otherwise a stolen session lets in a helper who has no app.
    it "takes a code too for who gets in, what they may do, and the limit" do
      careful = Careful.new
      person, _ = careful.office.add("Tom", AccessLevel::VIEWER)
      asked = ->(path : String, body : Hash(String, String) | Hash(String, Int64), method : String, code : String?) do
        headers = {"X-Requested-With" => "northstar", "Idempotency-Key" => Random::Secure.hex(8)}
        headers["X-Northstar-Code"] = code if code
        status, answer = careful.owner.send(path, body, method, headers: headers)
        {status, answer["error"]?.try(&.["code"].as_s)}
      end
      helper = {"name" => "Mallory", "email" => "m-#{Random::Secure.hex(4)}@example.com", "access" => "BOOKKEEPER"}
      asked.call("/v1/people", helper, "POST", nil).should eq({401, "code_required"})
      asked.call("/v1/people/#{person}", {"access" => "BOOKKEEPER"}, "PUT", nil).should eq({401, "code_required"})
      asked.call("/v1/policy", {"dualApprovalAbove" => 9_000_000_00_i64}, "PUT", nil).should eq({401, "code_required"})
      asked.call("/v1/policy", {"autoLimit" => 100_00_i64}, "PUT", nil).should eq({200, nil})
      asked.call("/v1/people", helper, "POST", careful.code).should eq({200, nil})
      careful.release(careful.code)[0].should eq 401
    end
  end
end
