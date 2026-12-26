require "./spec_helper"
require "./support/shop"

# Asking a customer to pay ahead: what they get, how it is paid, and what happens to money that comes at the wrong time.
module Northstar::Specs
  # An office whose customer was asked for $500.00.
  private class Asking < Shop
    getter asked : String

    def initialize(service : String = "square")
      super(service)
      ask("a1")[0].should eq 200
      @asked = token(@visitor.command("/v1/deposit-requests/a1/link")[1])
    end

    def ask(id : String, amount : Int64 = 50_000_i64, customer : String = "c1", about : String = "Roaster, half ahead", due : Time = Time.utc) : {Int32, JSON::Any}
      @visitor.command("/v1/deposit-requests/#{id}", {customerId: customer, amount: amount, description: about, dueDate: due.to_s("%F")}, "PUT")
    end

    def request(id : String = "a1") : DepositRequest
      books(&.deposit_request(id)).as(DepositRequest)
    end

    def withdraw(id : String = "a1") : {Int32, JSON::Any}
      @visitor.command("/v1/deposit-requests/#{id}/withdraw", {revision: request(id).revision})
    end

    def deposit : Deposit
      books(&.deposit(request.deposit_id.as(String))).as(Deposit)
    end

    def look(token : String = @asked) : {Int32, JSON::Any}
      Visitor.new.send("/v1/shared-invoices/look", {token: token})
    end

    def bank(id : String, amount : Int64) : Nil
      line = BankLine.new(id: id, on: Dates.of(Time.utc), amount: amount, description: "HARBOR INN", match: nil, revision: 1)
      Books.change(@office.org_id, &.add_bank_line(line))
    end

    def match(line : String, amount : Int64, request : String = "a1") : {Int32, JSON::Any}
      how = {kind: "invoices", allocations: [] of String, deposit: {customerId: "c1", amount: amount, requestId: request}}
      @visitor.command("/v1/bank-lines/#{line}/match", {revision: 1, how: how})
    end

    def mail : Azu::Mail::Message?
      before = Azu::Mail.deliveries.size
      Mailing.perform(work_of("mail").last)
      Azu::Mail.deliveries.last if Azu::Mail.deliveries.size > before
    end
  end

  private def self.said(answer : {Int32, JSON::Any}) : String
    answer[1].dig?("error", "message").try(&.as_s) || "done"
  end

  describe "Deposit requests", tags: "part6" do
    around_each do |example|
      SQUARE.clear
      with_services { example.run }
      SQUARE.failures, SQUARE.meanwhile, SQUARE.page = 0, nil, 100
    end

    it "have numbers of their own, and post nothing" do
      shop = Asking.new
      shop.ask("a2")[1]["request"]["number"].should eq 102
      {shop.request.number, shop.balance("2300"), shop.balance("1020")}.should eq({101, 0, 3000})
      said(shop.ask("a1")).should eq "This deposit request exists already."
      said(shop.ask("a_3")).should eq "This is not an id for a deposit request."
      said(shop.ask("a3", about: " ")).should eq "Say in up to 200 characters what the deposit is for."
      said(shop.ask("a3", due: Time.utc - 2.days)).should eq "The day to pay by has passed."
      said(shop.ask("a3", customer: "c9")).should eq "Choose a customer."
    end

    it "show a stranger with the link what is asked, and that it is no invoice" do
      shop = Asking.new
      status, shared = shop.look
      status.should eq 200
      paper = shared["paper"]
      {paper["request"], paper["number"], paper["due"], paper["items"][0]["description"], shared["services"]}
        .should eq({true, "101", 50_000, "Roaster, half ahead", ["square"]})
      paper.as_h.keys.sort!.should eq %w[address color company credited customer due dueDate instructions issueDate items number paid request state subtotal tax taxBps total]
      response = shop.stranger.client.request("POST", "/v1/shared-invoices/pdf", headers: {"X-Requested-With" => "northstar"}, json: {token: shop.asked})
      {response.status_code, response.headers["Content-Disposition"]}.should eq({200, %(inline; filename="deposit-request-101.pdf")})
      if Process.find_executable("pdftotext")
        file = File.tempfile("request", ".pdf", &.write(response.body.to_slice))
        text = `pdftotext -layout #{file.path} -`
        file.delete
        {"Deposit request 101", "This is not an invoice.", "Pay by", "500.00"}.each { |part| text.should contain(part) }
        text.should_not contain("Invoice date")
      end
      # A newer link ends the first one, and the invoice's link still leads to the invoice.
      shop.visitor.command("/v1/deposit-requests/a1/link")[0].should eq 200
      shop.look[0].should eq 410
      shop.look(shop.token)[1]["paper"]["number"].should eq "1001"
      shop.withdraw[0].should eq 200
      again = shop.token(shop.visitor.get("/v1/deposit-requests/a1/delivery")[1])
      shop.look(again)[1]["paper"]["state"].should eq "VOID"
    end

    it "are mailed with their link and a PDF, and not after they were withdrawn" do
      shop = Asking.new
      status, delivery = shop.visitor.command("/v1/deposit-requests/a1/send", {email: "pay@harbor.example"})
      {status, delivery["mails"][0]["status"], delivery["mails"][0]["requestId"]}.should eq({200, "WAITING", "a1"})
      mail = shop.mail.as(Azu::Mail::Message)
      {mail.subject, mail.attachments.map(&.filename)}.should eq({"Deposit request 101 from Office", ["deposit-request-101.pdf"]})
      {"here is deposit request 101 from Office", "$500.00 is to be paid by", "This is not an invoice.", delivery["link"].as_s}.each { |part| mail.text.to_s.should contain(part) }
      mail.html.to_s.should contain("See the request")
      shop.visitor.get("/v1/deposit-requests/a1/delivery")[1]["mails"][0]["status"].should eq "SENT"
      shop.visitor.get("/v1/invoices/i1/delivery")[1]["mails"].as_a.should be_empty

      shop.visitor.command("/v1/deposit-requests/a1/send", {email: "pay@harbor.example"})[0].should eq 200
      shop.withdraw[0].should eq 200
      shop.mail.should be_nil
      said(shop.visitor.command("/v1/deposit-requests/a1/send", {email: "pay@harbor.example"})).should eq "This deposit request was withdrawn, so it cannot be sent."
    end

    it "belong to one company, and a viewer only reads them" do
      shop, other = Asking.new, Office.new
      visitor = Visitor.new
      visitor.sign_in(other.email)
      visitor.command("/v1/deposit-requests/a1/withdraw", {revision: 1})[0].should eq 404
      visitor.command("/v1/deposit-requests/a1/link")[0].should eq 404
      visitor.command("/v1/deposit-requests/a1/send", {email: "a@b.example"})[0].should eq 404
      {"", "/delivery", "/pdf"}.each { |part| visitor.get("/v1/deposit-requests/a1#{part}")[0].should eq 404 }
      _, email = shop.office.add("Vera", AccessLevel::VIEWER)
      viewer = Visitor.new
      viewer.sign_in(email)
      viewer.command("/v1/deposit-requests/a1/withdraw", {revision: 1})[0].should eq 403
      viewer.command("/v1/deposit-requests/a1/link")[0].should eq 403
      viewer.get("/v1/deposit-requests/a1")[1]["depositRequests"][0]["number"].should eq 101
      viewer.get("/v1/deposit-requests?customer=c1")[1]["rows"]["depositRequests"].as_a.size.should eq 1
    end

    it "become the customer's deposit when they are paid online" do
      shop = Asking.new
      shop.paid(shop.asked)
      page = SQUARE.links.values.last
      {page["amount"], page["name"]}.should eq({50_000, "Deposit request 101 from Office"})
      shop.watch.compact.should be_empty
      paid = shop.deposit
      {paid.customer_id, paid.amount, paid.left, shop.request.open?}.should eq({"c1", 50_000, 50_000, false})
      {shop.balance("1030"), shop.balance("2300"), shop.balance("4010"), shop.problems}.should eq({50_000, -50_000, -3000, [] of String})
      shop.look[1]["paper"].as_h.select("due", "paid").should eq({"due" => 0, "paid" => 50_000})
      said(shop.pay(shop.asked)).should eq "Nothing is owed on this deposit request."
      said(shop.withdraw).should eq "This deposit request is not open."
    end

    it "are written down once, whoever asks and however often" do
      shop = Asking.new
      shop.paid(shop.asked)
      finished = Channel(Nil).new
      3.times { spawn { Visitor.new.send("/v1/shared-invoices/confirm", {token: shop.asked}); finished.send(nil) } }
      2.times { spawn { shop.watch; finished.send(nil) } }
      5.times { finished.receive }
      {shop.movements.size, shop.balance("2300"), shop.problems}.should eq({1, -50_000, [] of String})
    end

    it "go through the payout to the bank like every other payment" do
      shop = Asking.new
      id = shop.paid(shop.asked)
      shop.watch
      sql "UPDATE organizations SET auto_match = true WHERE id = $1", shop.office.org_id
      SQUARE.pay_out([{"CHARGE", 50_000_i64, 1_480_i64, {"payment_id" => id}}])
      2.times { shop.sync }
      shop.movements.map { |one| {one.amount, one.fee, one.undecided?} }.should eq [{50_000, 1_480, false}]
      line = BankLine.new(id: "square-paid", on: Dates.of(Time.utc), amount: 48_520, description: "Square Inc", match: nil, revision: 1)
      Books.change(shop.office.org_id, &.add_bank_line(line))
      BankMatching.perform(shop.work_of("match").first)
      {"1010", "1030", "2300", "5030"}.map { |account| shop.balance(account) }.should eq({48_520, 0, -50_000, 1_480})
      shop.problems.should be_empty
    end

    it "leave money that comes after they were withdrawn to a person" do
      shop = Asking.new
      shop.paid(shop.asked)
      shop.withdraw[0].should eq 200
      shop.watch
      late = shop.movements.first
      {late.request_id, late.undecided?, shop.request.withdrawn, shop.balance("2300")}.should eq({"a1", true, true, 0})
      # Somebody keeps it all the same.
      shop.visitor.command("/v1/movements/#{late.id}/post", {revision: 1, how: {kind: "deposit", customerId: "c1"}})[0].should eq 200
      {shop.request.deposit_id, shop.balance("2300"), shop.problems}.should eq({nil, -50_000, [] of String})
    end

    it "close their page when the bank brings the money first" do
      shop = Asking.new
      shop.pay(shop.asked)[0].should eq 200
      shop.bank("ahead", 50_000)
      shop.bank("less", 40_000)
      said(shop.match("less", 40_000)).should eq "This request is for 500.00. Keep the money without it, then withdraw the request."
      shop.match("ahead", 50_000)[0].should eq 200
      shop.watch.compact.should be_empty
      SQUARE.closed?.should be_true
      said(shop.match("less", 40_000)).should eq "This deposit request is not open."
      # And without the match it is open again.
      shop.visitor.command("/v1/bank-lines/ahead/unmatch", {revision: 2})[0].should eq 200
      {shop.request.open?, shop.look[1]["paper"]["due"], shop.balance("2300")}.should eq({true, 50_000, 0})
    end

    it "keep a second payment for a person, and one deposit for the first" do
      shop = Asking.new
      first = shop.pay(shop.asked)
      first[0].should eq 200
      shop.bank("ahead", 50_000)
      SQUARE.pay
      shop.match("ahead", 50_000)[0].should eq 200
      shop.watch
      second = shop.movements.first
      {second.undecided?, second.request_id, shop.balance("2300"), shop.problems}.should eq({true, "a1", -50_000, [] of String})
      shop.visitor.command("/v1/movements/#{second.id}/post", {revision: 1, how: {kind: "deposit", customerId: "c1"}})[0].should eq 200
      {shop.request.deposit_id, shop.balance("2300")}.should eq({"deposit-ahead-r1", -100_000})
    end

    it "let a refund at the service lower the deposit, and first take back what was used" do
      shop = Asking.new
      id = shop.paid(shop.asked)
      shop.watch
      deposit = shop.deposit
      shop.visitor.command("/v1/deposits/#{deposit.id}/uses", {revision: 1, invoiceId: "i1", amount: 3000})[0].should eq 200
      SQUARE.refund(id, 50_000)
      shop.sync
      refund = shop.movements.last
      {refund.kind, refund.deposit_id, refund.request_id, refund.payment_id}.should eq({MovementKind::REFUND, deposit.id, "a1", shop.movements.first.id})
      post = -> { shop.visitor.command("/v1/movements/#{refund.id}/post", {revision: 1, how: {kind: "deposit"}}) }
      said(post.call).should eq "Only 470.00 is left of this deposit. Take back what was used of it first."
      shop.visitor.command("/v1/deposits/#{deposit.id}/uses/use-#{deposit.id}-1/take-back", {revision: 2})[0].should eq 200
      post.call[0].should eq 200
      {shop.deposit.left, shop.request.open?, shop.balance("2300"), shop.balance("1030"), shop.problems}.should eq({0, false, 0, 0, [] of String})
    end

    it "work with PayPal too" do
      shop = Asking.new("paypal")
      shop.paid(shop.asked)
      shop.watch
      {shop.request.open?, shop.deposit.amount, shop.movements.first.service, shop.problems}.should eq({false, 50_000, "paypal", [] of String})
    end

    it "are kept by the database as they were sent" do
      shop = Asking.new
      {"amount_cents = 1", "description = 'More'", "deposit_id = 'gone'", "due_date = due_date + 1"}.each do |change|
        expect_raises(Exception, /does not pay|instead of changing/) { sql "UPDATE deposit_requests SET #{change} WHERE org_id = $1", shop.office.org_id }
      end
      shop.withdraw
      expect_raises(Exception, /withdraw it instead/) { sql "UPDATE deposit_requests SET withdrawn = false WHERE org_id = $1", shop.office.org_id }
    end
  end
end
