require "./spec_helper"
require "./support/office"

module Northstar::Specs
  # An office with one finalized invoice.
  private class Billing
    getter office = Office.new
    getter visitor = Visitor.new
    getter stranger = Visitor.new

    def initialize
      @visitor.sign_in(@office.email)
      @visitor.command("/v1/letterhead", {address: "1 Quay\nPort", instructions: "To account 12"}, "PUT")
      @visitor.command("/v1/customers", {id: "c1", name: "Harbor Inn", termsDays: 30, email: "pay@harbor.example"})
      today = Time.utc.to_s("%F")
      terms = {customerId: "c1", issueDate: today, dueDate: today, items: [{description: "Beans", quantity: 2, unitPrice: 1500}], taxBps: 0}
      @visitor.command("/v1/invoices/i1/finalize", {revision: 0, terms: terms})[0].should eq 200
    end

    def send(email = "Pay@Harbor.example ", message = "") : {Int32, JSON::Any}
      @visitor.command("/v1/invoices/i1/send", {email: email, message: message})
    end

    def token(delivery : JSON::Any) : String
      delivery["link"].as_s.split("/i#").last
    end

    # What the worker does with the mail that was asked for last.
    def work : Azu::Mail::Message?
      sql = "SELECT id, org_id, kind, key, input, attempts FROM job_outbox WHERE org_id = $1 AND kind = 'mail' ORDER BY id DESC LIMIT 1"
      item = DATABASE.with_connection(&.query_one(sql, @office.org_id, as: Work::Item))
      before = Azu::Mail.deliveries.size
      Work::Mailing.perform(item)
      Azu::Mail.deliveries.last if Azu::Mail.deliveries.size > before
    end
  end

  describe Invoices::SendService do
    it "mails an invoice with its link and the PDF, and says what became of it" do
      billing = Billing.new
      status, delivery = billing.send(message: "Thank you <3\n\n see you")
      status.should eq 200
      delivery["mails"][0]["email"].should eq "pay@harbor.example"
      delivery["mails"][0]["status"].should eq "WAITING"
      mail = billing.work.as(Azu::Mail::Message)
      mail.subject.should eq "Invoice 1001 from Office"
      mail.from.try(&.name).should eq "Office"
      mail.reply_to.try(&.email).should eq billing.office.email
      mail.text.to_s.should contain(delivery["link"].as_s)
      mail.text.to_s.should contain("$30.00 is due")
      mail.text.to_s.should_not contain("Hello")
      mail.html.to_s.should contain("Thank you &lt;3<br>see you")
      mail.attachments.map(&.filename).should eq ["invoice-1001.pdf"]
      String.new(mail.attachments[0].content[0, 5]).should eq "%PDF-"
      billing.visitor.get("/v1/invoices/i1/delivery")[1]["mails"][0]["status"].should eq "SENT"
    end

    it "escapes a customer's name in the mail" do
      billing = Billing.new
      Specs.sql("UPDATE customers SET name = 'Harbor <b>Inn</b>' WHERE org_id = $1", billing.office.org_id)
      billing.send
      billing.work.as(Azu::Mail::Message).html.to_s.should_not contain("<b>Inn")
    end

    it "sends nothing about an invoice that was voided meanwhile" do
      billing = Billing.new
      billing.send
      billing.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      billing.work.should be_nil
      billing.visitor.get("/v1/invoices/i1/delivery")[1]["mails"][0]["status"].should eq "REFUSED"
      billing.send[0].should eq 422
    end

    it "shows a stranger with the link the invoice and nothing else, until there is a newer link" do
      billing = Billing.new
      token = billing.token(billing.visitor.command("/v1/invoices/i1/link")[1])
      status, shared = billing.stranger.send("/v1/shared-invoices/look", {token: token})
      status.should eq 200
      shared["paper"]["due"].should eq 3000
      shared["paper"].as_h.keys.sort!.should eq %w[address color company credited customer due dueDate instructions issueDate items number paid state subtotal tax taxBps total]
      stored = DATABASE.with_connection(&.query_one("SELECT digest || sealed_token FROM invoice_links WHERE org_id = $1", billing.office.org_id, as: String))
      stored.should_not contain(token)
      billing.visitor.command("/v1/invoices/i1/link")
      billing.stranger.send("/v1/shared-invoices/look", {token: token})[0].should eq 410
      billing.stranger.send("/v1/shared-invoices/pdf", {token: "guess"})[0].should eq 410
    end

    it "sends no drafts, no invoices of others, nothing for a viewer and no mail for a sample" do
      billing, other = Billing.new, Office.new
      visitor = Visitor.new
      visitor.sign_in(other.email)
      visitor.command("/v1/invoices/i1/send", {email: "a@b.example"})[0].should eq 404
      visitor.get("/v1/invoices/i1/delivery")[0].should eq 404
      visitor.get("/v1/invoices/i1/pdf")[0].should eq 404
      _, email = billing.office.add("Vera", AccessLevel::VIEWER)
      viewer = Visitor.new
      viewer.sign_in(email)
      viewer.command("/v1/invoices/i1/send", {email: "a@b.example"})[0].should eq 403
      viewer.command("/v1/invoices/i1/link")[0].should eq 403
      viewer.get("/v1/invoices/i1/delivery")[0].should eq 200
      company = Company.new
      company.send("/v1/invoices/inv-halcyon/link", {} of String => String).status_code.should eq 422
      company.send("/v1/invoices/inv-bluebird-2026-11-20/send", {email: "a@b.example"}).status_code.should eq 422
      company.send("/v1/invoices/inv-bluebird-2026-11-20/link", {} of String => String).status_code.should eq 200
    end
  end

  describe Letterheads::UpdateService do
    # The start of a picture, two by one.
    picture = Bytes[0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 0, 0, 0xFF, 0xC0, 0, 11, 8, 0, 1, 0, 2, 3, 0, 0, 0, 0]

    it "keeps a picture, shows it to the company only, and takes it away" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      status, changed = visitor.command("/v1/logo", {logo: Base64.strict_encode(picture)}, "PUT")
      status.should eq 200
      path = changed["letterhead"]["logo"].as_s
      response = visitor.client.get(path)
      response.headers["Content-Type"].should eq "image/jpeg"
      response.body.to_slice.should eq picture
      Visitor.new.client.get(path).status_code.should eq 401
      visitor.command("/v1/logo", {logo: ""}, "PUT")[1]["letterhead"]["logo"]?.should be_nil
      visitor.client.get(path).status_code.should eq 404
    end

    it "takes only pictures it can print, and only from an owner" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      svg = "<svg xmlns='http://www.w3.org/2000/svg'/>".to_slice
      huge = Bytes.new(Logos::UpdateService::LARGEST_LOGO + 1).tap { |bytes| picture.copy_to(bytes) }
      wide = picture.dup.tap { |bytes| bytes[15] = 0xFF }
      {svg, huge, wide, picture[0, 10], Bytes[0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0, 0]}.each do |bytes|
        visitor.command("/v1/logo", {logo: Base64.strict_encode(bytes)}, "PUT")[0].should eq 422
      end
      _, email = office.add("Bo", AccessLevel::BOOKKEEPER)
      visitor.sign_in(email)
      visitor.command("/v1/logo", {logo: Base64.strict_encode(picture)}, "PUT")[0].should eq 403
      visitor.command("/v1/letterhead", {instructions: "To my account"}, "PUT")[0].should eq 403
    end
  end
end
