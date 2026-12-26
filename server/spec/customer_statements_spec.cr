require "./spec_helper"
require "./support/billing"

# What one customer was billed, paid and still owes. The walks compare it with the interface's own count.
module Northstar::Specs
  private class Accounting < Billing
    TODAY = Time.utc.to_s("%F")

    def statement(from : String = TODAY, to : String = TODAY, id : String = "c1") : {Int32, JSON::Any}
      @visitor.get("/v1/customers/#{id}/statement?from=#{from}&to=#{to}")
    end

    def send(email = "Pay@Harbor.example ", message = "", from = TODAY, to = TODAY) : {Int32, JSON::Any}
      @visitor.command("/v1/customers/c1/statement/send", {from: from, to: to, email: email, message: message})
    end

    def deliver : Azu::Mail::Message?
      before = Azu::Mail.deliveries.size
      Mailing.perform(work_of("mail").last)
      Azu::Mail.deliveries.last if Azu::Mail.deliveries.size > before
    end
  end

  describe "A customer's statement", tags: "part6" do
    it "is what a person counts" do
      shop = Accounting.new
      shop.visitor.command("/v1/invoices/i1/payments", {revision: 1, amount: 1_000, on: Accounting::TODAY})[0].should eq 200
      shop.add_invoice("i2", 500)
      status, found = shop.statement
      status.should eq 200
      found["lines"].as_a.map { |line| {line["kind"], line["number"], line["amount"]} }.should eq [{"INVOICE", "1001", 3_000}, {"CUSTOMER_PAYMENT", "1001", -1_000}, {"INVOICE", "1002", 1_000}]
      {found["before"], found["after"], found["deposits"]}.should eq({0, 3_000, 0})
      found["documents"].as_a.map { |one| {one["id"], one["left"]} }.should eq [{"i1", 2_000}, {"i2", 1_000}]
    end

    it "begins with opening balances, until they are taken back" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      start = Time.utc.at_beginning_of_month
      on, due, dated = {start, start - 40.days, start - 70.days}.map { |day| Dates::WIRE.format(day) }
      opening = {start: on, bank: 0, nextInvoice: 1001, balances: [{account: "3010", amount: 30_000}], bills: [] of String, invoices: [{customer: "Harbor Inn", number: "A-1", issueDate: dated, dueDate: due, due: 30_000}]}
      visitor.command("/v1/opening", {opening: opening})[0].should eq 200
      id = visitor.get("/v1/books")[1]["customers"][0]["id"]
      read = -> { visitor.get("/v1/customers/#{id}/statement?from=#{dated}&to=#{Accounting::TODAY}")[1] }
      read.call["lines"].as_a.map { |line| {line["kind"], line["number"], line["amount"]} }.should eq [{"OPENING", "A-1", 30_000}]
      visitor.command("/v1/opening/take-back")[0].should eq 200
      visitor.get("/v1/books")[1]["customers"].as_a.each { |one| visitor.get("/v1/customers/#{one["id"]}/statement?from=#{dated}&to=#{Accounting::TODAY}")[1]["after"].should eq 0 }
    end

    it "is mailed when somebody asks, as a PDF" do
      shop = Accounting.new
      status, delivery = shop.send
      status.should eq 200
      {delivery["mails"][0]["email"], delivery["mails"][0]["status"], delivery["link"]?}.should eq({"pay@harbor.example", "WAITING", nil})
      mail = shop.deliver.as(Azu::Mail::Message)
      mail.subject.should eq "Statement from Office"
      {mail.from.try(&.name), mail.reply_to.try(&.email)}.should eq({"Office", shop.office.email})
      mail.text.to_s.should contain("$30.00")
      mail.text.to_s.should contain("To account 12")
      mail.attachments.map(&.filename).should eq ["statement-#{Accounting::TODAY}-#{Accounting::TODAY}.pdf"]
      String.new(mail.attachments[0].content[0, 5]).should eq "%PDF-"
      shop.visitor.get("/v1/customers/c1/statement/delivery")[1]["mails"][0]["status"].should eq "SENT"
      shop.visitor.get("/v1/invoices/i1/delivery")[1]["mails"].as_a.should be_empty
    end

    it "says what somebody wrote with it, and runs nothing in it" do
      shop = Accounting.new
      Specs.sql("UPDATE customers SET name = 'Harbor <b>Inn</b>' WHERE org_id = $1", shop.office.org_id)
      shop.send(message: "Dear <i>you</i>")
      html = shop.deliver.as(Azu::Mail::Message).html.to_s
      html.should contain("Dear &lt;i&gt;you")
      html.should_not contain("<b>Inn")
    end

    it "is for days that have begun, a year at most, and for somebody in these books" do
      shop = Accounting.new
      today = Time.utc
      day = ->(days : Int32) { Dates::WIRE.format(today + days.days) }
      { {day.call(0), day.call(-1)}, {day.call(1), day.call(2)}, {day.call(-366), day.call(0)}, {"", "x"} }.each do |first, last|
        {first, last, shop.statement(first, last)[0], shop.send(from: first, to: last)[0]}.should eq({first, last, 422, 422})
      end
      shop.statement(day.call(-300), day.call(9))[1]["to"].should eq day.call(0)
      shop.statement(id: "c2")[0].should eq 404
      shop.visitor.command("/v1/customers/c2/statement/send", {from: day.call(0), to: day.call(0), email: "a@b.example"})[0].should eq 404
      shop.send(email: "nobody")[0].should eq 422
      shop.send(from: day.call(-20), to: day.call(-10))[0].should eq 422
      shop.work_of("mail").should be_empty
    end

    it "is read by a viewer and sent by nobody but a bookkeeper, and never from a sample" do
      shop = Accounting.new
      _, email = shop.office.add("Vera", AccessLevel::VIEWER)
      viewer = Visitor.new
      viewer.sign_in(email)
      today = Accounting::TODAY
      viewer.get("/v1/customers/c1/statement?from=#{today}&to=#{today}")[0].should eq 200
      viewer.command("/v1/customers/c1/statement/send", {from: today, to: today, email: "a@b.example"})[0].should eq 403
      company = Company.new
      company.send("/v1/customers/parallel/statement/send", {from: "2026-12-01", to: "2026-12-24", email: "a@b.example"}).status_code.should eq 422
      pdf = company.get("/v1/customers/parallel/statement/pdf?from=2026-12-01&to=2026-12-31")
      {pdf.status_code, pdf.headers["Content-Disposition"], pdf.body[0, 5]}.should eq({200, %(inline; filename="statement-2026-12-01-2026-12-24.pdf"), "%PDF-"})
    end

    it "counts what was paid ahead by itself, as long as it was there" do
      company = Company.new
      line = company.books["bankLines"].as_a.find!(&.["id"].==("line-40"))
      how = {kind: "invoices", allocations: [] of String, deposit: {customerId: "oakline", amount: 64_000}}
      company.send("/v1/bank-lines/line-40/match", {revision: line["revision"], how: how}).status_code.should eq 200
      on = company.books["deposits"][0]["on"].as_s
      held = ->(to : String) { JSON.parse(company.get("/v1/customers/oakline/statement?from=2026-12-01&to=#{to}").body)["deposits"] }
      held.call(on).should eq 64_000
      held.call(Dates::WIRE.format(Dates.read(on) - 1.day)).should eq 0
      deposit = company.books["deposits"][0]
      used = company.send("/v1/deposits/#{deposit["id"]}/uses", {revision: deposit["revision"], invoiceId: "inv-oakline-2026-12-15", amount: 8_000})
      used.status_code.should eq 200
      held.call("2026-12-24").should eq 56_000
    end

    it "has a mail for days and a customer, or for a document, and nothing in between" do
      shop = Accounting.new
      shop.send
      refused_by("customer_mails_one_document") { Specs.sql("UPDATE customer_mails SET invoice_id = 'i1' WHERE org_id = $1", shop.office.org_id) }
      refused_by("statement_has_days") { Specs.sql("UPDATE customer_mails SET to_date = NULL WHERE org_id = $1", shop.office.org_id) }
    end

    it "goes on over the page on paper" do
      shop = Accounting.new
      books = Books.view(shop.office.org_id, &.itself)
      today = Dates.of(Time.utc)
      line = StatementLine.new(on: today, kind: SourceType::INVOICE, undone: nil, invoice_id: "i1", number: "1001", due_date: today, amount: 100_i64)
      statement = Books::CustomerAccount.read(books, "c1", today, today)
      paper = StatementPaper.of(books, statement.copy_with(lines: Array.new(80, line), after: 8_000_i64))
      pdf = StatementPdf.write(paper, nil)
      String.new(pdf).scan("/Type /Page ").size.should be > 2
    end
  end
end
