require "./spec_helper"
require "./support/office"

# The file somebody brings to the bank: what is in it, who may have it, and when it is gone.
module Northstar::Specs
  private WALKED = JSON.parse(File.read("#{__DIR__}/fixtures/payment-walks.json"))

  private DETAILS = {
    bankName: "First Bank", routing: "021000021", originId: "123456789", companyId: "1234567890", companyName: "Office",
    balancedBy: {routing: "021000021", number: "777000888", kind: "CHECKING"},
  }

  # A real company with a vendor whose account is confirmed, and one bill.
  private class Sender
    getter office = Office.new
    getter owner = Visitor.new
    getter account : VendorAccount

    def initialize
      @owner.sign_in(@office.email)
      @account = VendorAccount.new(
        id: "va-fern", vendor_id: "v-fern", holder: "Fern & Field LLC", last4: "0042", kind: AccountKind::CHECKING, business: true,
        status: VendorAccountStatus::CONFIRMED, entered_by: @office.person_id, entered_at: Time.utc, confirmed_by: @office.person_id, confirmed_at: Time.utc,
      )
      Books.change(@office.org_id) do |books|
        books.add_vendor(Vendor.new(id: "v-fern", name: "Fern & Field", bank_last4: ""))
        books.add_vendor_account(@account, BankAccount.new(routing: "011401533", number: "9988770042", kind: AccountKind::CHECKING))
        today = Dates.of(books.now)
        entry = JournalPoster.new(books, @office.person_id, books.now).post(EntryDraft.new(
          posting_date: today, source: Source.new(type: SourceType::BILL, id: "b-1"), description: "Fern & Field, F-1",
          lines: [JournalLine.debit("5020", 500_00_i64), JournalLine.credit("2010", 500_00_i64)], idempotency_key: "b-1"))
        books.add_bill(Bill.new(id: "b-1", vendor_id: "v-fern", number: "F-1", bill_date: today, due_date: today, amount: 500_00_i64, paid: 0_i64, account: "5020", entry_id: entry.id, proposal_id: nil, voided: false, revision: 1))
      end
    end

    def set_up(details = DETAILS, by = @owner)
      by.send("/v1/bank-file", details, method: "PUT")
    end

    def pay : Nil
      @owner.command("/v1/payment-runs", {id: "run", way: "FILE", payments: [{billId: "b-1", revision: 1, amount: 500_00}]})[0].should eq 200
      @owner.command("/v1/payment-runs/run/release", {revision: 1})[0].should eq 200
    end

    def file(by = @owner) : {Int32, String}
      response = by.client.get("/v1/payment-runs/run/file")
      {response.status_code, response.body}
    end

    # Everything the database has of it, as it lies there.
    def kept : String
      DATABASE.with_connection(&.query_one(<<-SQL, @office.org_id, as: String))
        SELECT concat((SELECT string_agg(r::text, '') FROM payment_runs r WHERE org_id = $1), (SELECT string_agg(s::text, '') FROM bank_file_settings s WHERE org_id = $1),
          (SELECT string_agg(c::text, '') FROM commands c WHERE org_id = $1))
        SQL
    end
  end

  describe "The file of a payment" do
    it "is the one the interface writes, every time" do
      company = Company.new(Snapshot.from_json(WALKED["start"].to_json))
      company.get("/v1/payment-runs/run-waiting/file").status_code.should eq 422
      company.send("/v1/payment-runs/run-waiting/release", {revision: 1}, actor: "elena").status_code.should eq 200
      2.times { company.get("/v1/payment-runs/run-waiting/file").body.should eq WALKED["file"].as_s }
    end

    it "pays the confirmed account, takes the money from the company's own, and lies sealed until it is sent" do
      sender = Sender.new
      sender.set_up[0].should eq 200
      sender.pay
      status, file = sender.file
      status.should eq 200
      entries = file.lines.select(&.starts_with?('6'))
      entries.map { |line| {line[1, 2], line[3, 9], line[12, 17].strip, line[29, 10].to_i} }.should eq [
        {"22", "011401533", "9988770042", 500_00}, {"27", "021000021", "777000888", 500_00},
      ]
      sender.kept.should_not match(/9988770042|777000888/)
      on = Dates.of(Time.utc).to_s("%F")
      sender.owner.command("/v1/payment-runs/run/confirm", {revision: 2, on: on})[0].should eq 200
      sender.file[0].should eq 422
      DATABASE.with_connection(&.query_one("SELECT count(sealed_file) FROM payment_runs WHERE org_id = $1", sender.office.org_id, as: Int64)).should eq 0
      Books::CheckService.problems(sender.office.org_id).should be_empty
    end

    it "is held back once a vendor is paid somewhere else" do
      sender = Sender.new
      sender.set_up
      sender.pay
      sender.owner.send("/v1/vendors/v-fern/account/va-fern", method: "DELETE")[0].should eq 200
      status, body = sender.file
      {status, body.includes?("bank details of Fern & Field changed")}.should eq({422, true})
      # It may be at the bank by now, which only people know.
      sender.owner.command("/v1/payment-runs/run/confirm", {revision: 2, on: Dates.of(Time.utc).to_s("%F")})[0].should eq 200
    end

    it "is nothing for viewers, strangers or another company" do
      sender = Sender.new
      sender.set_up
      sender.pay
      viewer = Visitor.new
      viewer.sign_in(sender.office.add("Bo", AccessLevel::VIEWER)[1])
      sender.file(by: viewer)[0].should eq 403
      sender.file(by: Visitor.new)[0].should eq 401
      sender.file(by: Sender.new.owner)[0].should eq 404
    end

    it "is fixed once it is released, whoever asks PostgreSQL" do
      sender = Sender.new
      sender.set_up
      sender.pay
      refused_by("payment_is_fixed") { sql "UPDATE payment_runs SET sealed_file = 'x' WHERE org_id = $1", sender.office.org_id }
    end
  end

  describe "Setting up the bank file" do
    it "is for owners, and shows the end of the account only" do
      sender = Sender.new
      sender.owner.get("/v1/bank-file")[1].as_h.should be_empty
      bookkeeper = Visitor.new
      bookkeeper.sign_in(sender.office.add("Bo", AccessLevel::BOOKKEEPER)[1])
      sender.set_up(by: bookkeeper)[0].should eq 403
      bookkeeper.get("/v1/bank-file")[0].should eq 403
      sender.owner.get("/v1/books")[1]["ways"].as_a.should be_empty
      saved = sender.set_up[1]["settings"]
      {saved["balancedLast4"], saved["companyId"]}.should eq({"0888", "1234567890"})
      sender.owner.get("/v1/bank-file")[1].to_json.should_not contain "777000888"
      sender.owner.get("/v1/books")[1]["ways"].should eq ["FILE"]
    end

    it "takes only what a bank can read" do
      sender = Sender.new
      [
        DETAILS.merge({routing: "021000012"}), DETAILS.merge({originId: "12-34"}), DETAILS.merge({companyId: "ÄÖ"}), DETAILS.merge({companyName: "日本"}),
        DETAILS.merge({balancedBy: {routing: "021000021", number: "12", kind: "CHECKING"}}),
      ].each do |wrong|
        status, body = sender.set_up(wrong)
        {status, body["error"]["code"].as_s}.should eq({422, "invalid_input"})
      end
      sender.owner.get("/v1/books")[1]["ways"].as_a.should be_empty
      Company.new.send("/v1/bank-file", DETAILS, method: "PUT").status_code.should eq 422
    end
  end
end
