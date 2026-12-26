require "./spec_helper"
require "./support/office"
require "./support/services"

# Paying vendors through Plaid: money goes there first, leaves once, and is followed until it cannot come back any more.
module Northstar::Specs
  private class Transferring
    getter office = Office.new
    getter owner = Visitor.new
    getter clock : Azu::Clock::Fake

    def initialize(@clock)
      @owner.sign_in(@office.email)
      books do |books|
        {"fern" => 500_00_i64, "moss" => 300_00_i64}.each { |name, amount| owe(books, name, amount) }
      end
    end

    def org_id : Int64
      @office.org_id
    end

    def books(& : Books -> T) : T forall T
      Books.change(org_id) { |books| yield books }
    end

    private def owe(books : Books, name : String, amount : Int64) : Nil
      today, id = Dates.of(books.now), "b-#{name}"
      books.add_vendor(Vendor.new(id: "v-#{name}", name: name.capitalize, bank_last4: ""))
      confirm(books, name, "va-#{name}")
      entry = JournalPoster.new(books, @office.person_id, books.now).post(EntryDraft.new(
        posting_date: today, source: Source.new(type: SourceType::BILL, id: id), description: name,
        lines: [JournalLine.debit("5020", amount), JournalLine.credit("2010", amount)], idempotency_key: id))
      books.add_bill(Bill.new(id: id, vendor_id: "v-#{name}", number: "#{name}/7", bill_date: today, due_date: today, amount: amount, paid: 0_i64, account: "5020",
        entry_id: entry.id, proposal_id: nil, voided: false, revision: 1))
    end

    def confirm(books : Books, name : String, id : String) : Nil
      books.vendor_account("v-#{name}", VendorAccountStatus::CONFIRMED).try { |before| books.replace_vendor_account(before) }
      books.add_vendor_account(VendorAccount.new(
        id: id, vendor_id: "v-#{name}", holder: "#{name.capitalize} LLC", last4: "0042", kind: AccountKind::CHECKING, business: true,
        status: VendorAccountStatus::CONFIRMED, entered_by: @office.person_id, entered_at: books.now, confirmed_by: @office.person_id, confirmed_at: books.now,
      ), BankAccount.new(routing: "011401533", number: "9988770042", kind: AccountKind::CHECKING))
    end

    # Prepared and released.
    def pay(names = %w[fern moss], id = "run") : Nil
      payments = names.map { |name| bill(name).try { |bill| {billId: bill.id, revision: bill.revision, amount: bill.due} } }
      @owner.command("/v1/payment-runs", {id: id, way: "PLAID", payments: payments})[0].should eq 200
      @owner.command("/v1/payment-runs/#{id}/release", {revision: 1})[0].should eq 200
    end

    # What the worker does each time its row is due.
    def work : Time::Span
      Transfers::RunService.new(org_id).call
    end

    def later(span : Time::Span) : Time::Span
      @clock.advance(span)
      work
    end

    def run(id = "run") : PaymentRun
      Books.view(org_id, &.payment_run(id)).as(PaymentRun)
    end

    def items(id = "run") : Array(String)
      run(id).items.map(&.status.to_s)
    end

    def bill(name : String) : Bill
      Books.view(org_id, &.bill("b-#{name}")).as(Bill)
    end

    def balances : Array(Int64)
      Books.view(org_id) { |books| %w[1015 2010 2020 1030].map { |account| books.balance(account) } }
    end

    def deposit : FakePlaid::Sweep
      PLAID.sweeps.last
    end

    # What would go out now: the subject, and whether it leads to the payment.
    def mails : Array({String, Bool})
      inputs = DATABASE.with_connection(&.query_all("SELECT input::text FROM job_outbox WHERE org_id = $1 AND kind = 'mail' AND input->>'letter' = 'unpaid' ORDER BY id", org_id, as: String))
      Books.view(org_id) { |books| inputs.compact_map { |input| Letters.new(books).write(JSON.parse(input)) } }
        .map { |mail| {mail.subject, mail.text.to_s.includes?("/payments?payment=run")} }
    end

    def problems : Array(String)
      Books::CheckService.problems(org_id)
    end
  end

  private def self.transferring(available = 0_i64, &) : Nil
    with_services do
      clock = Azu::Clock::Fake.new(Time.utc)
      Azu::Clock.use(clock) do
        company = Transferring.new(clock)
        PLAID.available = available
        paying_through_plaid(company.org_id) do
          yield company
          company.problems.should be_empty
        end
      end
    end
  end

  describe "Paying through Plaid", tags: "part6" do
    it "moves the money there first, and pays each bill once when it has arrived" do
      transferring do |company|
        company.pay
        company.work.should eq Transfers::RunService::WAITING
        {company.deposit.amount, company.deposit.description, PLAID.payments.size}.should eq({-800_00, "NS1", 0})
        {company.run.trouble, Books.view(company.org_id, &.plaid_money).try(&.arriving)}.should eq({nil, 800_00})
        company.balances.should eq [800_00, -800_00, -800_00, 0]
        2.times { company.later(1.day) }
        PLAID.become(company.deposit, "settled")
        company.later(1.hour)
        {PLAID.sweeps.size, company.items, company.run.trouble}.should eq({1, %w[OPEN OPEN], nil})
        PLAID.become(company.deposit, "funds_available")
        company.later(1.hour)
        PLAID.payments.map { |one| {one.amount, one.description} }.should eq [{500_00, "fern7"}, {300_00, "moss7"}]
        PLAID.permissions.values.map { |one| {one.holder, one.klass, one.account} }.first.should eq({"Fern LLC", "ccd", "pay-011401533/9988770042"})
        {company.run.status, company.items}.should eq({PaymentRunStatus::SENT, %w[PAID PAID]})
        company.balances.should eq [0, 0, -800_00, 0]
        company.later(1.hour).should eq Transfers::RunService::QUIET
        {PLAID.payments.size, PLAID.sweeps.size, company.bill("fern").paid}.should eq({2, 1, 500_00})
      end
    end

    it "takes what is there, and only asks the bank for the rest" do
      transferring(available: 600_00_i64) do |company|
        company.pay
        company.work
        {company.items, company.deposit.amount, company.run.status}.should eq({["PAID", "OPEN"], -200_00, PaymentRunStatus::RELEASED})
        PLAID.become(company.deposit, "funds_available")
        company.later(4.days)
        {company.items, PLAID.available, PLAID.sweeps.size}.should eq({["PAID", "PAID"], 0, 1})
      end
    end

    it "asks the bank for several payments together only what is missing" do
      transferring(available: 100_00_i64) do |company|
        company.pay(%w[fern], "one")
        company.pay(%w[moss], "two")
        company.work
        PLAID.sweeps.map(&.amount).should eq [-400_00, -300_00]
      end
    end

    %w[/transfer/migrate_account /transfer/authorization/create /transfer/create].each do |path|
      it "pays once when the answer of #{path} is lost" do
        transferring(available: 800_00_i64) do |company|
          company.pay
          PLAID.lost << path
          company.work.should eq Transfers::RunService::SOON
          company.later(5.minutes)
          {company.items, PLAID.payments.map(&.amount), PLAID.available}.should eq({["PAID", "PAID"], [500_00, 300_00], 0})
        end
      end

      it "pays once when #{path} was never reached, however long Plaid is away" do
        transferring(available: 800_00_i64) do |company|
          company.pay
          PLAID.meanwhile = ->(asked : FakeService::Asked) { PLAID.failures = 1 if asked.path == path; nil }
          3.times { company.later(4.minutes) }
          PLAID.meanwhile = nil
          PLAID.failures = 0
          company.later(4.minutes)
          {company.items, PLAID.payments.map(&.amount), PLAID.available}.should eq({["PAID", "PAID"], [500_00, 300_00], 0})
        end
      end
    end

    it "moves money once when the answer to that is lost" do
      transferring do |company|
        company.pay
        PLAID.lost << "/transfer/ledger/deposit"
        company.work
        company.later(5.minutes)
        company.later(2.days)
        {PLAID.sweeps.size, company.balances[0]}.should eq({1, 800_00})
      end
    end

    it "does not send again what Plaid does not know an hour later" do
      transferring(available: 800_00_i64) do |company|
        company.pay(%w[fern])
        PLAID.meanwhile = ->(asked : FakeService::Asked) { PLAID.failures = 1 if asked.path == "/transfer/create"; nil }
        company.work
        PLAID.meanwhile = nil
        PLAID.failures = 0
        company.later(60.minutes)
        company.items.should eq %w[OPEN]
        company.owner.command("/v1/payment-runs/run/cancel", {revision: company.run.revision})[1]["error"]["message"].as_s.should contain "is being asked"
        company.later(40.minutes)
        item = company.run.items.first
        {item.status, item.reason, company.run.status, PLAID.payments.size}.should eq({PaymentItemStatus::REFUSED, Transfers::SendService::NEVER_SENT, PaymentRunStatus::CANCELLED, 0})
        company.pay(%w[fern], "again")
        company.work
        PLAID.payments.size.should eq 1
      end
    end

    it "finds a payment whose answer was lost even days later" do
      transferring(available: 800_00_i64) do |company|
        company.pay(%w[fern])
        PLAID.lost << "/transfer/create"
        company.work
        PLAID.come_back(PLAID.payments.first)
        company.later(3.days)
        {PLAID.payments.size, company.items, company.bill("fern").paid}.should eq({1, %w[RETURNED], 0})
      end
    end

    it "is done by one worker at a time" do
      transferring(available: 800_00_i64) do |company|
        company.pay
        done = Channel(Nil).new
        4.times { spawn { company.work; done.send(nil) } }
        4.times { done.receive }
        company.later(5.minutes)
        {PLAID.payments.size, company.items}.should eq({2, %w[PAID PAID]})
      end
    end

    it "owes a bill again when its payment comes back, and says why" do
      transferring(available: 800_00_i64) do |company|
        company.pay
        company.work
        PLAID.come_back(PLAID.payments.first)
        2.times { company.later(2.days) }
        item = company.run.items.first
        {item.status, item.reason, company.bill("fern").paid, company.run.status}.should eq({PaymentItemStatus::RETURNED, "No account or unable to locate account", 0, PaymentRunStatus::SENT})
        company.balances.should eq [-300_00, -500_00, 0, 0]
        company.mails.should eq [{"A payment to Fern came back", true}]
        company.pay(%w[fern], "again")
        company.work
        {company.items("again"), company.bill("fern").paid}.should eq({["PAID"], 500_00})
      end
    end

    it "gives up a payment that Plaid does not allow, and makes the others" do
      transferring(available: 800_00_i64) do |company|
        company.pay
        PLAID.decision = {"declined", "RISK"}
        PLAID.meanwhile = ->(asked : FakeService::Asked) { PLAID.decision = nil if asked.path == "/transfer/authorization/create" && asked.json["amount"] == "300.00"; nil }
        company.work
        PLAID.meanwhile = nil
        {company.items, company.run.items.first.reason, company.run.status}.should eq({["REFUSED", "PAID"], "Plaid finds this payment too risky.", PaymentRunStatus::SENT})
        company.bill("fern").paid.should eq 0
        company.mails.should eq [{"A payment to Fern was not made", true}]
        # Somebody pays it another way before the mail goes out.
        company.books { |books| books.save_bill(company.bill("fern").copy_with(paid: 500_00_i64)) }
        company.mails.should be_empty
        company.books { |books| books.save_bill(company.bill("fern").copy_with(paid: 0_i64)) }
      end
    end

    it "waits when Plaid says that the money is not there after all" do
      transferring(available: 800_00_i64) do |company|
        company.pay(%w[fern])
        PLAID.decision = {"declined", "NSF"}
        company.work
        company.items.should eq %w[OPEN]
        PLAID.decision = nil
        company.later(2.minutes)
        company.items.should eq %w[PAID]
      end
    end

    it "tells Plaid of a vendor's account anew when its access is gone" do
      transferring(available: 800_00_i64) do |company|
        company.pay(%w[fern])
        PLAID.decision = {"declined", "NSF"}
        company.work
        PLAID.decision = nil
        PLAID.gone << "pay-011401533/9988770042"
        company.later(2.minutes)
        company.items.should eq %w[OPEN]
        company.later(2.minutes)
        company.items.should eq %w[PAID]
      end
    end

    it "pays nobody whose bank details changed since" do
      transferring(available: 800_00_i64) do |company|
        company.pay
        company.books { |books| company.confirm(books, "fern", "va-other") }
        company.work
        {company.items, company.run.items.first.reason}.should eq({["REFUSED", "PAID"], Transfers::NoteService::CHANGED})
      end
    end

    it "calls off what was not sent yet, and leaves the money at Plaid" do
      transferring(available: 500_00_i64) do |company|
        company.pay
        company.work
        company.owner.command("/v1/payment-runs/run/cancel", {revision: company.run.revision})[0].should eq 200
        {company.items, company.run.status}.should eq({["PAID", "DROPPED"], PaymentRunStatus::SENT})
        PLAID.become(company.deposit, "funds_available")
        company.later(4.days)
        {PLAID.payments.size, PLAID.available, company.balances[0]}.should eq({1, 300_00, -200_00})
      end
    end

    it "asks the bank only once, says that the money did not come, and pays when it comes another way" do
      transferring do |company|
        company.pay
        company.work
        PLAID.become(company.deposit, "failed")
        2.times { company.later(1.day) }
        {PLAID.sweeps.size, company.run.trouble, company.balances}.should eq({1, Transfers::RunService::FAILED, [0, -800_00, 0, 0]})
        PLAID.become(PLAID.move(-800_00_i64), "funds_available")
        company.later(1.day)
        {company.items, company.run.trouble, company.balances}.should eq({["PAID", "PAID"], nil, [0, 0, -800_00, 0]})
      end
    end

    it "does not collect again with the next payment what did not arrive" do
      transferring do |company|
        company.pay(%w[fern])
        company.work
        PLAID.become(company.deposit, "failed")
        company.later(1.day)
        company.pay(%w[moss], id: "next")
        company.work
        {PLAID.sweeps.map(&.amount), company.balances[0]}.should eq({[-500_00, -300_00], 300_00})
      end
    end

    it "says so when Plaid refuses to move the money" do
      transferring do |company|
        PLAID.refusals["/transfer/ledger/deposit"] = "TRANSFER_LIMIT_REACHED"
        company.pay
        2.times { company.later(1.minute) }
        {company.run.trouble, PLAID.asked_for("/transfer/ledger/deposit").count { |asked| asked.json["description"] == "NS1" && asked.json["amount"] == "800.00" } >= 1}.should eq({Transfers::RunService::FAILED, true})
        company.balances[0].should eq 0
      end
    end

    it "says so when Plaid takes nothing from Northstar, and goes on by itself" do
      transferring(available: 800_00_i64) do |company|
        company.work
        company.pay
        PLAID.refusals["/transfer/event/sync"] = "INVALID_API_KEYS"
        company.work
        company.run.trouble.to_s.should contain "INVALID_API_KEYS"
        PLAID.refusals.clear
        company.later(5.minutes)
        {company.items, company.run.trouble}.should eq({["PAID", "PAID"], nil})
      end
    end

    it "writes down money that somebody moves in Plaid's dashboard, and takes it back when that failed" do
      transferring(available: 1_000_00_i64) do |company|
        company.work
        sweep = PLAID.move(250_00_i64)
        company.later(1.hour)
        company.balances.should eq [-250_00, -800_00, 0, 250_00]
        PLAID.available += 250_00
        PLAID.become(sweep, "failed")
        company.later(1.hour)
        company.balances.should eq [0, -800_00, 0, 0]
      end
    end

    it "keeps what the bank showed already when money that arrived is sent back" do
      transferring do |company|
        company.pay
        company.work
        sweep = company.deposit
        company.books do |books|
          line = BankLine.new(id: "line", on: Dates.of(books.now), description: "PLAID #{sweep.id[0, 8]} CCD", amount: -800_00_i64, match: nil, takes_back: nil, revision: 1)
          books.add_bank_line(line)
          found = Matching.exact(line, books.waiting_items, books.waiting_payouts, books).as(Array(ClearingItem))
          BankLines::MatchService.new(books, company.office.person_id, books.now).call("line", 1, BankMatch.from_json({kind: "clearing", itemIds: found.map(&.id), acceptFee: false}.to_json))
        end
        PLAID.become(sweep, "returned")
        company.later(1.day)
        company.balances.should eq [0, -800_00, 0, 800_00]
        Books.view(company.org_id, &.waiting_items).map { |item| {item.id, item.mark} }.should eq [{"#{sweep.id}-back", sweep.id[0, 8]}]
      end
    end

    it "tells of a difference that stays for a day" do
      transferring(available: 100_00_i64) do |company|
        money = -> { Books.view(company.org_id, &.plaid_money).as(PlaidMoney) }
        explain = ->(amount : Int64, account : String) { company.owner.command("/v1/plaid-money/explain", {amount: amount, account: account})[0] }
        company.work
        # What lay there before is not from here, so somebody says where it came from.
        money.call.difference.should eq 100_00
        explain.call(99_00_i64, "3010").should eq 409
        explain.call(100_00_i64, "2010").should eq 422
        explain.call(100_00_i64, "3010").should eq 200
        explain.call(100_00_i64, "3010").should eq 409
        {money.call.difference, company.balances[0], company.problems}.should eq({nil, 100_00, [] of String})
        PLAID.available += 7_00
        company.later(1.hour)
        {money.call.available, money.call.difference}.should eq({107_00, nil})
        company.later(25.hours)
        money.call.difference.should eq 7_00
        PLAID.available -= 7_00
        company.later(1.hour)
        money.call.difference.should be_nil
        # A fee.
        PLAID.available -= 2_50
        company.later(1.hour)
        company.later(25.hours)
        explain.call(-2_50_i64, "5030").should eq 200
        company.later(1.hour)
        {money.call.difference, company.balances[0]}.should eq({nil, 97_50})
      end
    end

    it "is held by PostgreSQL, whatever the program does" do
      transferring(available: 800_00_i64) do |company|
        company.pay
        company.work
        org = company.org_id
        refused_by("transfer_is_fixed") { Specs.sql("UPDATE plaid_transfers SET authorization_id = 'another' WHERE org_id = $1 AND bill_id = 'b-fern'", org) }
        refused_by("transfer_is_fixed") { Specs.sql("UPDATE plaid_transfers SET transfer_id = NULL WHERE org_id = $1", org) }
        refused_by("transfer_is_fixed") { Specs.sql("UPDATE plaid_transfers SET run_id = 'other' WHERE org_id = $1", org) }
        refused_by("transfer_is_one_payment") do
          Specs.sql("INSERT INTO plaid_transfers SELECT org_id, run_id, 'b-other', 'k', NULL, 'a', now(), transfer_id FROM plaid_transfers WHERE org_id = $1 LIMIT 1", org)
        end
        refused_by("plaid_deposits") { 2.times { Specs.sql("INSERT INTO plaid_deposits (org_id, run_id, amount_cents, first_asked_at) VALUES ($1, 'run', 1, now())", org) } }
        Specs.sql("UPDATE plaid_deposits SET refused = true WHERE org_id = $1", org)
      end
    end

    it "sends nothing for a worker that slept while the payment was called off" do
      transferring(800_00_i64) do |company|
        company.pay(%w[fern])
        slow = company.books { |books| Transfers::NoteService.new(books, Transfers::FollowService::AGENT, books.now).claim("run", "b-fern") }.as(Transfers::NoteService::Claim)
        # Another worker finds that nothing was asked for, and somebody cancels.
        Transfers::SendService.new(company.org_id, "run", "b-fern").look(slow.row)
        company.owner.command("/v1/payment-runs/run/cancel", {revision: 2})[0].should eq 200
        company.books { |books| Transfers::NoteService.new(books, Transfers::FollowService::AGENT, books.now).permitted("run", "b-fern", "late") }.should be_nil
        {company.items, PLAID.payments.size}.should eq({["DROPPED"], 0})
      end
    end

    it "keeps a permission that another worker was given" do
      transferring(800_00_i64) do |company|
        company.pay(%w[fern])
        note = ->(books : Books) { Transfers::NoteService.new(books, Transfers::FollowService::AGENT, books.now) }
        company.books { |books| note.call(books).claim("run", "b-fern") }
        company.books { |books| note.call(books).permitted("run", "b-fern", "first-#{Random::Secure.hex(4)}") }
        company.books { |books| note.call(books).rest("run", "b-fern") }
        # So nobody can call it off while it may be on its way.
        company.owner.command("/v1/payment-runs/run/cancel", {revision: 2})[0].should eq 422
        sql "UPDATE payment_run_items SET status = 'REFUSED' WHERE org_id = $1", company.org_id
      end
    end

    it "is offered to one company only, and keeps no numbers in the open" do
      transferring(available: 800_00_i64) do |company|
        other = Office.new
        {company.org_id, other.org_id}.map { |id| Books.view(id, &.ways) }.should eq({["PLAID"], [] of String})
        Transfers::RunService.new(other.org_id).call.should eq Transfers::RunService::NOT_HERE
        company.pay
        company.work
        Specs.everything_about(company.org_id).should_not match(/9988770042|pay-0114/)
        PlaidTransfers.plan
        DATABASE.with_connection(&.query_all("SELECT kind FROM job_outbox WHERE org_id = $1 AND kind = 'plaid-money' AND done_at IS NULL", company.org_id, as: String)).size.should eq 1
      end
    end
  end
end
