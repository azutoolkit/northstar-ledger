require "./spec_helper"
require "./support/office"

module Northstar::Specs
  private def self.owner_of(office : Office) : Visitor
    Visitor.new.tap(&.sign_in(office.email))
  end

  private def self.first_day(back : Int32 = 1) : String
    Time.utc.at_beginning_of_month.shift(months: -back).to_s("%F")
  end

  private def self.day(back : Int32) : String
    (Time.utc - back.days).to_s("%F")
  end

  # 5,000.00 in the bank, 1,200.00 owed to the company, 700.00 owed by it, equipment and what is left as equity.
  private def self.opening(start : String = first_day, **changes)
    {start: start, bank: 5_000_00, next_invoice: 501,
     invoices: [{customer: "Harbor Inn", email: "pay@harbor.example", number: "A-499", issueDate: day(100), dueDate: day(70), due: 1_200_00}],
     bills: [{vendor: "Mill & Co", number: "77", billDate: day(90), dueDate: day(60), due: 700_00}],
     balances: [{account: "1510", amount: 2_000_00}, {account: "1520", amount: 500_00}, {account: "3010", amount: 7_000_00}],
    }.merge(changes)
  end

  private def self.post(owner : Visitor, given) : {Int32, JSON::Any}
    given = given.to_h.transform_keys { |key| key == :next_invoice ? "nextInvoice" : key.to_s }
    owner.command("/v1/opening", {opening: given})
  end

  private def self.books(office : Office) : JSON::Any
    JSON.parse(Books::SnapshotReader.read_all(office.org_id).to_json)
  end

  private def self.message(answer : {Int32, JSON::Any}) : String
    answer[1]["error"]["message"].as_s
  end

  describe Openings::CreateService do
    it "starts the books with what the company had and owed" do
      office = Office.new
      owner = owner_of(office)
      _, before = owner.get("/v1/opening")
      {before["entry"]?, before["nextInvoice"], before["months"].size}.should eq({nil, 1001, 13})
      status, state = post(owner, opening(first_day(3), invoices: [{customer: "Harbor Inn", number: "A-499", issueDate: day(200), dueDate: day(150), due: 1_200_00}],
        bills: [{vendor: "Mill & Co", number: "77", billDate: day(190), dueDate: day(150), due: 700_00}]))
      {status, state["kept"]?, state["entry"]["postingDate"], state["entry"]["source"]["type"]}.should eq({200, nil, first_day(3), "OPENING"})
      now = books(office)
      now["balances"].should eq(JSON.parse({"1010" => 5_000_00, "1020" => 1_200_00, "1510" => 2_000_00, "1520" => -500_00, "2010" => -700_00, "3010" => -7_000_00}.to_json))
      {now["bankBalance"], now["periods"][0]["start"], now["lastInvoice"]}.should eq({5_000_00, first_day(3), 500})
      {now["invoices"][0]["reference"], now["invoices"][0]["number"], now["bills"][0]["opening"]}.should eq({"A-499", nil, true})
      Books::CheckService.problems(office.org_id).should be_empty
    end

    it "goes on from there: payments, credit, numbers and closing" do
      office = Office.new
      owner = owner_of(office)
      post(owner, opening(first_day(1))).first.should eq 200
      now = books(office)
      invoice, bill = now["invoices"][0]["id"], now["bills"][0]["id"]
      message(owner.command("/v1/invoices/#{invoice}/void", {revision: 1})).should start_with("This invoice came with the opening balances")
      message(owner.command("/v1/entries/#{now["journal"][0]["id"]}/reverse")).should start_with("Opening balances are taken back")
      _, paid = owner.command("/v1/invoices/#{invoice}/payments", {revision: 1, amount: 200_00, on: day(0)})
      paid["entry"]["description"].should eq "Payment from Harbor Inn, invoice A-499"
      owner.command("/v1/bills/#{bill}/payments", {revision: 1, amount: 700_00, on: day(0)}).first.should eq 200
      message(owner.command("/v1/opening/take-back")).should start_with("Invoice A-499 has been paid")
      customer = now["customers"][0]["id"]
      terms = {customerId: customer, issueDate: day(0), dueDate: day(0), items: [{description: "Beans", quantity: 1, unitPrice: 100}], taxBps: 0}
      owner.command("/v1/invoices/first/finalize", {revision: 0, terms: terms})[1]["invoice"]["number"].should eq 501
      owner.command("/v1/periods/#{first_day(1)}/lock").first.should eq 200
      Books::CheckService.problems(office.org_id).should be_empty
    end

    it "is taken back whole, and can be done again" do
      office = Office.new
      owner = owner_of(office)
      post(owner, opening).first.should eq 200
      message(post(owner, opening)).should start_with("Opening balances are in the books already")
      status, state = owner.command("/v1/opening/take-back")
      {status, state["entry"]?, state["nextInvoice"]}.should eq({200, nil, 1001})
      now = books(office)
      {now["bankBalance"], now["balances"].as_h.values.map(&.as_i64).uniq!}.should eq({0, [0]})
      {now["invoices"][0]["state"], now["bills"][0]["voided"], now["journal"][1]["postingDate"]}.should eq({"VOID", true, first_day})
      Books::CheckService.problems(office.org_id).should be_empty
      message(owner.command("/v1/opening/take-back")).should eq "There are no opening balances to take back."
      # An earlier month, a later one, and the same customer.
      post(owner, opening(first_day(2), invoices: [] of String, bills: [] of String, balances: [{account: "3010", amount: 5_000_00}])).first.should eq 200
      owner.command("/v1/opening/take-back").first.should eq 200
      post(owner, opening).first.should eq 200
      books(office)["customers"].size.should eq 1
      Books::CheckService.problems(office.org_id).should be_empty
    end

    it "stays while one of its bills is in a payment that has not left" do
      office = Office.new
      owner = owner_of(office)
      post(owner, opening).first.should eq 200
      bill_id = books(office)["bills"][0]["id"].as_s
      Books.change(office.org_id) do |books|
        bill = books.bill(bill_id).as(Bill)
        books.add_vendor_account(VendorAccount.new(
          id: "va", vendor_id: bill.vendor_id, holder: "Mill", last4: "0042", kind: AccountKind::CHECKING, business: true, status: VendorAccountStatus::CONFIRMED,
          entered_by: office.person_id, entered_at: books.now, confirmed_by: office.person_id, confirmed_at: books.now,
        ), BankAccount.new(routing: "011401533", number: "9988770042", kind: AccountKind::CHECKING))
        item = PaymentItem.new(bill_id: bill.id, vendor_id: bill.vendor_id, number: bill.number, account_id: "va", last4: "0042", amount: 100_00_i64, status: PaymentItemStatus::OPEN, payment_id: nil, reason: nil)
        books.add_payment_run(PaymentRun.new(id: "run", number: 1, way: PaymentWay::FILE, status: PaymentRunStatus::PREPARED, prepared_by: office.person_id, prepared_at: books.now,
          released_at: nil, pay_on: nil, sent_on: nil, items: [item], revision: 1))
      end
      message(owner.command("/v1/opening/take-back")).should eq "Bill 77 is in a payment that has not left. Cancel that first."
      owner.command("/v1/payment-runs/run/cancel", {revision: 1}).first.should eq 200
      owner.command("/v1/opening/take-back").first.should eq 200
    end

    it "stays once its month is locked" do
      office = Office.new
      owner = owner_of(office)
      post(owner, opening).first.should eq 200
      owner.command("/v1/periods/#{first_day}/lock").first.should eq 200
      message(owner.command("/v1/opening/take-back")).should end_with("is locked.")
      owner.get("/v1/opening")[1]["kept"].as_s.should end_with("is locked.")
    end

    it "refuses what does not add up or cannot be, and leaves nothing behind" do
      office = Office.new
      owner = owner_of(office)
      invoice = {customer: "Harbor Inn", number: "1", issueDate: day(100), dueDate: day(70), due: 100}
      {
        "The credits are 100.00 more"           => opening(bank: 4_900_00),
        "The books cannot start with"           => opening(first_day(13)),
        "Cash comes from the bank balance"      => opening(balances: [{account: "1010", amount: 1}]),
        "Loans is there twice"                  => opening(balances: [{account: "2500", amount: 1}, {account: "2500", amount: 1}]),
        "Invoice 1 is in the list twice"        => opening(invoices: [invoice, invoice.merge({customer: " harbor  INN"})]),
        "Invoice 1: the date must be before"    => opening(invoices: [invoice.merge({issueDate: day(0), dueDate: day(0)})]),
        "Invoice 1: the due date is before"     => opening(invoices: [invoice.merge({dueDate: day(101)})]),
        "Invoice 1: what is still owed must be" => opening(invoices: [invoice.merge({due: 0})]),
        "Invoice 1: give the name"              => opening(invoices: [invoice.merge({customer: "Win at evil.example"})]),
        "Invoice 1: this is not an email"       => opening(invoices: [invoice.merge({email: "nobody"})]),
        "Every invoice needs its number"        => opening(invoices: [invoice.merge({number: " "})]),
        "The next invoice number must be"       => opening(next_invoice: 0),
        "This is more than an account can hold" => opening(bank: Int64::MAX),
        "There is nothing to bring along"       => opening(bank: 0, invoices: [] of String, bills: [] of String, balances: [] of String),
      }.each do |problem, given|
        status, answer = post(owner, given)
        {status, message({status, answer})[0, problem.size]}.should eq({422, problem})
      end
      now = books(office)
      {now["journal"].size, now["customers"].size, now["periods"][0]["start"]}.should eq({0, 0, first_day(0)})
    end

    it "is refused when the books hold something older" do
      office = Office.new
      owner = owner_of(office)
      owner.command("/v1/bank-lines/import", {name: "a.csv", content: "Date,Description,Amount\n#{first_day(0)},X,1.00\n"}).first.should eq 200
      post(owner, opening(first_day(1))).first.should eq 200
      owner.command("/v1/opening/take-back").first.should eq 200
      owner.command("/v1/bank-lines/import", {name: "b.csv", content: "Date,Description,Amount\n#{first_day(1)},X,1.00\n"}).first.should eq 200
      owner.get("/v1/opening")[1]["months"][0].should eq first_day(1)
      message(post(owner, opening(first_day(0)))).should start_with("The books cannot start with")
    end

    it "is an owner's to do and to see" do
      office = Office.new
      _, email = office.add("Tom", AccessLevel::BOOKKEEPER)
      tom = Visitor.new
      tom.sign_in(email)
      tom.get("/v1/opening").first.should eq 403
      post(tom, opening).first.should eq 403
      tom.command("/v1/opening/take-back").first.should eq 403
      tom.send("/v1/opening/list", {content: ""}).first.should eq 403
    end

    it "finds duplicates among old bills, and learns nothing else from them" do
      office = Office.new
      owner = owner_of(office)
      bills = (1..4).map { |number| {vendor: "Mill & Co", number: number.to_s, billDate: day(90 + number), dueDate: day(60), due: 100_00} }
      post(owner, opening(invoices: [] of String, bills: bills, balances: [{account: "3010", amount: 4_600_00}])).first.should eq 200
      Books.view(office.org_id) do |books|
        vendor = books.vendors.first
        books.recent_bills(vendor.id).should be_empty
        books.bill_numbered(vendor.id, "3").should_not be_nil
      end
    end
  end

  describe "Trying opening balances" do
    it "in one month after another leaves no month out" do
      office = Office.new
      owner = owner_of(office)
      [11, 5, 8].each do |back|
        post(owner, opening(first_day(back), invoices: [] of String, bills: [] of String, balances: [{account: "3010", amount: 5_000_00}])).first.should eq 200
        periods = Books.view(office.org_id, &.periods)
        periods.each_cons_pair { |one, following| following.start.should eq(one.end + 1.day) }
        owner.command("/v1/opening/take-back", {} of String => String).first.should eq 200
      end
    end

    it "gives a vendor written two ways one name, as later bills do" do
      office = Office.new
      owner = owner_of(office)
      bills = [{"Oakdale Supply Inc", "OS-1"}, {"OAKDALE SUPPLY, INC.", "OS-2"}].map { |vendor, number| {vendor: vendor, number: number, billDate: day(90), dueDate: day(60), due: 100_00} }
      post(owner, opening(invoices: [] of String, bills: bills, balances: [{account: "3010", amount: 4_800_00}])).first.should eq 200
      Books.view(office.org_id, &.vendors).map(&.name).should eq(["Oakdale Supply Inc"])
    end
  end

  describe Openings::ReadListService do
    it "reads what the old books export, and leaves what it cannot read to a person" do
      rows = Openings::ReadListService.new.call("A/R Aging Detail\n\nCustomer,Num,Date,Due Date,Amount,Open Balance\nHarbor Inn,12,11/02/2026,12/02/2026,500.00,\"1,250.50\"\nMill,13,soon,,9,x\nTOTAL,,,,,1250.50\n")
      rows.map { |row| {row.party, row.number, row.issued, row.due_date, row.due} }.should eq([
        {"Harbor Inn", "12", "2026-11-02", "2026-12-02", 1_250_50_i64}, {"Mill", "13", nil, nil, nil},
      ])
    end

    it "refuses what is no such list, and what is made to exhaust it" do
      ["", "Name,Number\nA,1", "Customer,Number,Date,Balance\n", "Customer,Number,Date,Balance\n" + "a,1,2026-01-01,1\n" * 1_100, "a," * 1_000_000,
       "Customer,Number,Date,Balance\na,1,2026-01-01,1\n\0b,2,2026-01-01,1"].each do |text|
        expect_raises(Refusal) { Openings::ReadListService.new.call(text) }
      end
    end
  end
end
