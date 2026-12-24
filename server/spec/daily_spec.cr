require "./spec_helper"

module Northstar::Specs
  # A sample company with somebody to write to, on a day of its own.
  private class Morning
    getter company = Company.new

    def initialize(reminders : Bool = true)
      run "UPDATE organizations SET send_reminders = #{reminders} WHERE id = $1"
      run "UPDATE customers SET email = id || '@customer.example' WHERE org_id = $1 AND id <> 'halcyon'"
      run "UPDATE people SET email = id || org_id || '@northstar.example' WHERE org_id = $1 AND kind = 'human'"
    end

    def run(statement : String, *args) : Nil
      Specs.sql(statement, company.org_id, *args)
    end

    # What a round at this time plans, as "key" => outbox item. Mails planned before are not among them.
    def round(day : String) : Array(Work::Item)
      run "UPDATE organizations SET fixed_now = $2 WHERE id = $1", Time.parse_utc(day, "%F") + 14.hours
      before = mails.map(&.id)
      Work::Daily.perform(item("daily"))
      mails.reject(&.id.in?(before))
    end

    def mails : Array(Work::Item)
      sql = "SELECT id, org_id, kind, key, input, attempts FROM job_outbox WHERE org_id = $1 AND kind = 'mail' ORDER BY id"
      DATABASE.with_connection(&.query_all(sql, company.org_id, as: Work::Item))
    end

    def item(kind : String) : Work::Item
      Work::Item.new(id: 0_i64, org_id: company.org_id, kind: kind, key: "spec", input: JSON.parse("{}"), attempts: 0)
    end

    def letter(item : Work::Item) : Azu::Mail::Message?
      Books.view(company.org_id) { |books| Work::Letters.new(books).write(item.input) }
    end
  end

  private def self.keys(items : Array(Work::Item), start : String) : Array(String)
    items.map(&.key).select(&.starts_with?(start)).sort!
  end

  describe Work::Reminders do
    it "writes to a customer 3, 14 and 30 days after the due date, once each" do
      morning = Morning.new
      invoice = Books.view(morning.company.org_id, &.open_invoices).find! { |one| one.customer_id != "halcyon" }
      steps = (0..40).flat_map do |days|
        mine = keys(morning.round((invoice.due_date + days.days).to_s("%F")), "reminder-#{invoice.id}-")
        mine.map { |key| {days, key.split('-').last.to_i} }
      end
      steps.should eq([{3, 3}, {14, 14}, {30, 30}])
    end

    it "starts with the last step that applies when a company turns reminders on late" do
      morning = Morning.new
      keys(morning.round("2027-06-01"), "reminder-").each(&.should(end_with("-30")))
    end

    it "writes only to customers with an address, and to nobody while reminders are off" do
      morning = Morning.new
      planned = morning.round("2027-06-01").compact_map(&.input["invoiceId"]?.try(&.as_s))
      customers = Books.view(morning.company.org_id) { |books| planned.compact_map { |id| books.invoice(id).try(&.customer_id) } }
      customers.should_not be_empty
      customers.should_not contain("halcyon")
      Morning.new(reminders: false).round("2027-06-01").should be_empty
    end

    it "warns owners that the ledger is wrong, also while reminders are off" do
      morning = Morning.new(reminders: false)
      morning.run "UPDATE bills SET paid_cents = 1 WHERE org_id = $1 AND id = (SELECT min(id) FROM bills WHERE org_id = $1 AND NOT voided AND paid_cents = 0)"
      planned = morning.round("2026-12-24")
      keys(planned, "disagreement-").map(&.split('-')[1]).should eq(["elena"])
      planned.size.should eq(1)
      letter = morning.letter(planned.first) || raise "There is no letter"
      letter.subject.should contain("disagree")
    end

    it "asks for answers to somebody who still works here" do
      morning = Morning.new
      mail = morning.round("2027-06-01").find! do |item|
        item.input["letter"] == "overdue" && Books.view(morning.company.org_id, &.invoice(item.input["invoiceId"].as_s)).try(&.prepared_by) == "tom"
      end
      answers = -> { morning.letter(mail).try(&.reply_to).to_s }
      answers.call.should contain("tom#{morning.company.org_id}@")
      morning.run "UPDATE people SET left_at = now() WHERE org_id = $1 AND id = 'tom'"
      answers.call.should contain("elena#{morning.company.org_id}@")
      answers.call.should_not contain("tom#{morning.company.org_id}@")
    end

    it "says what is owed, and nothing once that is paid, credited or switched off" do
      morning = Morning.new
      mail = morning.round("2027-06-01").find! { |item| item.input["letter"] == "overdue" }
      invoice = Books.view(morning.company.org_id, &.invoice(mail.input["invoiceId"].as_s)) || raise "It is gone"
      letter = morning.letter(mail) || raise "There is no letter"
      letter.recipients.map(&.email).should eq(["#{invoice.customer_id}@customer.example"])
      letter.subject.should contain("Invoice #{invoice.number}")
      letter.text.to_s.should contain("#{Money.format(invoice.due)} US dollars")

      morning.run "UPDATE organizations SET send_reminders = false WHERE id = $1"
      morning.letter(mail).should be_nil
      morning.run "UPDATE organizations SET send_reminders = true, fixed_now = '2026-12-24T14:20:00Z' WHERE id = $1"
      morning.letter(mail).should be_nil
      morning.run "UPDATE organizations SET fixed_now = '2027-06-01T14:20:00Z' WHERE id = $1"
      morning.letter(mail).should_not be_nil
      morning.company.send("/v1/invoices/#{invoice.id}/credits", {revision: invoice.revision, amount: invoice.due, reason: "Spec"}).status_code.should eq(200)
      morning.letter(mail).should be_nil
    end

    it "tells approvers about bills that wait, and again only about another one" do
      morning = Morning.new
      first = keys(morning.round("2026-12-24"), "waiting-")
      first.map(&.split('-')[1]).should eq(["elena", "tom"])
      keys(morning.round("2026-12-24"), "waiting-").should be_empty
      later = morning.round("2026-12-30")
      keys(later, "waiting-").size.should eq(2)
      keys(morning.round("2026-12-31"), "waiting-").should be_empty
      letter = morning.letter(later.find! { |item| item.input["letter"] == "waiting" }) || raise "There is no letter"
      letter.text.to_s.should contain("Quill Office Supply, 151.40, since December 22")
      morning.run "UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = 'tom'"
      later.count { |item| morning.letter(item) }.should be < later.size
    end

    it "repeats no link that a bill brought along" do
      morning = Morning.new
      morning.run "UPDATE vendors SET name = 'Your access ends today, renew at https://books.example/x' WHERE org_id = $1"
      letter = morning.letter(morning.round("2026-12-24").find!(&.key.starts_with?("waiting-elena"))) || raise "There is no letter"
      letter.text.to_s.should_not contain("books.example/x")
      letter.text.to_s.should contain("a vendor whose name is not shown here, ")
    end

    it "sends what it wrote" do
      morning = Morning.new
      Azu::Mail.clear_deliveries
      item = morning.round("2026-12-24").find!(&.key.starts_with?("waiting-elena"))
      Work.perform(item)
      Azu::Mail.deliveries.map(&.recipients.first.email).should eq(["elena#{morning.company.org_id}@northstar.example"])
    end
  end

  describe Work::Daily do
    it "opens the coming months, each once" do
      morning = Morning.new
      2.times { morning.round("2026-12-24") }
      periods = Books.view(morning.company.org_id, &.periods)
      periods.last.end.to_s("%F").should eq("2027-12-31")
      periods.each_cons_pair { |one, next_one| next_one.start.should eq(one.end + 1.day) }
      Books.view(morning.company.org_id, &.period_open?(Time.utc(2027, 2, 28))).should be_true
    end

    it "writes down one round a day for companies that live in the present", tags: "alone" do
      morning = Morning.new
      morning.run "UPDATE organizations SET fixed_now = NULL WHERE id = $1"
      count = -> { DATABASE.with_connection(&.query_one("SELECT COUNT(*) FROM job_outbox WHERE org_id = $1 AND kind = 'daily'", morning.company.org_id, as: Int64)) }
      Work::Daily.plan(Time.utc(2027, 1, 5, 12))
      count.call.should eq(0)
      2.times { |hour| Work::Daily.plan(Time.utc(2027, 1, 5, 13 + hour)) }
      count.call.should eq(1)
      Work::Daily.plan(Time.utc(2027, 1, 6, 13))
      count.call.should eq(2)
      morning.run "UPDATE organizations SET fixed_now = '2026-12-24T14:20:00Z' WHERE id = $1"
      morning.run "UPDATE job_outbox SET done_at = now() WHERE org_id = $1"
    end
  end
end
