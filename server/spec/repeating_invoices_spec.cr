require "./spec_helper"
require "./support/office"

# Invoices that come back: which days they are for, what goes out by itself, and what stays a draft and why.
module Northstar::Specs
  BEANS = [InvoiceItem.new(description: "Beans", quantity: 2, unit_price: 100_00_i64)]

  # An office on January 31, with one customer.
  private class Returning
    getter clock : Azu::Clock::Fake
    getter office = Office.new
    @revisions = 0

    def initialize(@clock : Azu::Clock::Fake)
      change do |books|
        books.open_months_ahead
        books.add_customer(Customer.new(id: "c1", name: "Harbor Inn", terms_days: 30, email: "pay@harbor.example", address: nil))
      end
    end

    def change(& : Books -> T) : T forall T
      Books.change(@office.org_id) { |books| yield books }
    end

    def terms(every : Rhythm = Rhythm::MONTH, first : String = "2027-01-31", last : String? = nil, sends : Bool = false, items : Array(InvoiceItem) = BEANS, tax_bps : Int32 = 0) : RepeatingTerms
      RepeatingTerms.new(customer_id: "c1", items: items, tax_bps: tax_bps, every: every, first_day: day(first), last_day: last.try { |text| day(text) }, sends: sends)
    end

    def save(terms : RepeatingTerms, revision : Int32 = 0, by : String = @office.person_id) : RepeatingInvoice
      change { |books| RepeatingInvoices::SaveService.new(books, by, books.now).call("r1", revision, terms).repeating }
    end

    def pause : RepeatingInvoice
      change { |books| RepeatingInvoices::PauseService.new(books, @office.person_id, books.now).call("r1", repeating.revision).repeating }
    end

    def resume : RepeatingInvoice
      change { |books| RepeatingInvoices::ResumeService.new(books, @office.person_id, books.now).call("r1", repeating.revision).repeating }
    end

    def repeating : RepeatingInvoice
      Books.view(@office.org_id, &.repeating_invoice("r1")).as(RepeatingInvoice)
    end

    def day(text : String) : Day
      Dates::WIRE.parse(text)
    end

    def waiting(kind : String = "repeating") : Array(WorkItem)
      sql = "SELECT id, org_id, kind, key, input, attempts FROM job_outbox WHERE org_id = $1 AND kind = $2 AND done_at IS NULL ORDER BY id"
      DATABASE.with_connection(&.query_all(sql, @office.org_id, kind, as: WorkItem))
    end

    # The worker, once a day until this one.
    def wait_until(text : String) : Nil
      @clock.advance(day(text) + 14.hours - @clock.now)
      work
    end

    def work : Nil
      change { |books| books.open_months_ahead; Repeating.plan(books) }
      until (items = waiting).empty?
        items.each { |item| Outbox.attend(item.id) { |found| Repeating.perform(found) } }
      end
    end

    def invoices : Array(Invoice)
      sql = "SELECT id FROM invoices WHERE org_id = $1 ORDER BY position"
      ids = DATABASE.with_connection(&.query_all(sql, @office.org_id, as: String))
      Books.view(@office.org_id) { |books| ids.compact_map { |id| books.invoice(id) } }
    end

    def dates : Array(String)
      invoices.map { |invoice| Dates::WIRE.format(invoice.issue_date) }
    end

    # What the only invoice became, and what it says about that.
    def outcome : {InvoiceState, String?}
      invoices.size.should eq 1
      {invoices[0].state, invoices[0].note}
    end
  end

  private def self.returning(& : Returning ->) : Nil
    clock = Azu::Clock::Fake.new(Time.utc(2027, 1, 31, 9))
    Azu::Clock.use(clock) { yield Returning.new(clock) }
  end

  describe "Repeating invoices", tags: "part6" do
    it "bill the last day of a shorter month, and the 31st again after it" do
      returning do |shop|
        shop.save(shop.terms)
        shop.work
        shop.wait_until("2027-02-27")
        shop.dates.should eq ["2027-01-31"]
        shop.wait_until("2027-02-28")
        shop.wait_until("2027-03-31")
        shop.dates.should eq ["2027-01-31", "2027-02-28", "2027-03-31"]
        shop.invoices.map(&.state.draft?).should eq [true, true, true]
        shop.invoices.map { |invoice| {invoice.repeating_id, invoice.repeated_on, invoice.note} }.first.should eq({"r1", shop.day("2027-01-31"), nil})
        shop.invoices.last.due_date.should eq shop.day("2027-04-30")
      end
    end

    it "find the days the interface finds" do
      returning do |shop|
        leap = shop.save(shop.terms(Rhythm::YEAR, "2028-02-29"))
        {"2028-01-01" => "2028-02-29", "2028-03-01" => "2029-02-28", "2031-03-01" => "2032-02-29"}.each do |from, expected|
          leap.next_day(shop.day(from)).should eq shop.day(expected)
        end
        week = shop.save(shop.terms(Rhythm::WEEK, "2027-12-24", "2028-01-08"), 1)
        week.next_day(shop.day("2027-12-25")).should eq shop.day("2027-12-31")
        week.next_day(shop.day("2028-01-01")).should eq shop.day("2028-01-07")
        week.next_day(shop.day("2028-01-08")).should be_nil
      end
    end

    it "make up the days that were missed, each with its own date" do
      returning do |shop|
        shop.save(shop.terms(Rhythm::WEEK, "2027-02-01"))
        shop.wait_until("2027-02-16")
        shop.dates.should eq ["2027-02-01", "2027-02-08", "2027-02-15"]
        shop.repeating.next_on.should eq shop.day("2027-02-22")
      end
    end

    it "bill a day once, however many workers try" do
      returning do |shop|
        shop.save(shop.terms)
        item = shop.waiting.first
        done = Channel(Nil).new
        4.times { spawn { Repeating.perform(item); done.send(nil) } }
        4.times { done.receive }
        shop.dates.should eq ["2027-01-31"]
        # Not even a program with a bug gets a second one in.
        shop.change do |books|
          books.add_invoice(shop.invoices.first.copy_with(id: "other", repeating_id: nil, repeated_on: nil))
        end
        refused_by("day_is_billed_once") { shop.change(&.mark_repeated("other", "r1", shop.day("2027-01-31"))) }
      end
    end

    it "do not bill what passed while they were paused, but the day itself" do
      returning do |shop|
        shop.save(shop.terms(Rhythm::WEEK, "2027-01-31"))
        shop.pause.next_on.should be_nil
        shop.work
        shop.invoices.should be_empty
        shop.resume.next_on.should eq shop.day("2027-01-31")
        shop.work
        shop.pause
        shop.wait_until("2027-02-20")
        shop.resume.next_on.should eq shop.day("2027-02-21")
        shop.dates.should eq ["2027-01-31"]
      end
    end

    it "end with the last day" do
      returning do |shop|
        shop.save(shop.terms(last: "2027-02-28"))
        shop.wait_until("2027-06-01")
        shop.dates.should eq ["2027-01-31", "2027-02-28"]
        shop.repeating.next_on.should be_nil
        expect_raises(Refusal, "No day is left before the last one.") { shop.save(shop.terms(last: "2027-02-28"), shop.repeating.revision) }
        shop.save(shop.terms(last: "2027-07-31"), shop.repeating.revision).next_on.should eq shop.day("2027-06-30")
      end
    end

    it "are dated today when their month is locked" do
      returning do |shop|
        shop.save(shop.terms(sends: true))
        shop.change { |books| books.lock_period(books.periods.find!(&.takes?(shop.day("2027-01-31")))) }
        shop.wait_until("2027-02-03")
        shop.dates.should eq ["2027-02-03"]
        shop.outcome.should eq({InvoiceState::ISSUED, nil})
        shop.invoices[0].repeated_on.should eq shop.day("2027-01-31")
      end
    end

    it "go out by themselves when that was allowed" do
      returning do |shop|
        shop.save(shop.terms(sends: true))
        shop.work
        shop.outcome.should eq({InvoiceState::ISSUED, nil})
        shop.waiting("mail").size.should eq 1
        mails = Books.view(shop.office.org_id, &.mails_of(SentDocument.of(shop.invoices[0])))
        mails.map { |mail| {mail.email, mail.sent_by} }.should eq [{"pay@harbor.example", shop.office.person_id}]
        Books::CheckService.problems(shop.office.org_id).should be_empty
      end
    end

    it "wait for more room when too many mails went out, and lose nothing" do
      returning do |shop|
        shop.save(shop.terms(sends: true))
        Delivering::MAILS.times { Delivering.count(shop.office.org_id) }
        item = shop.waiting.first
        Repeating.perform(item).as(Time::Span).should be <= Attempts::WINDOW
        shop.invoices.should be_empty
        shop.clock.advance(Attempts::WINDOW + 1.minute)
        Repeating.perform(item).should be_nil
        shop.outcome.should eq({InvoiceState::ISSUED, nil})
      end
    end

    describe "stay a draft" do
      it "without an email address" do
        returning do |shop|
          shop.save(shop.terms(sends: true))
          shop.change { |books| books.save_customer(books.customer("c1").as(Customer).copy_with(email: nil)) }
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. This customer has no email address."})
          shop.waiting("mail").should be_empty
        end
      end

      it "with another address than the one that was allowed, until somebody allows that" do
        returning do |shop|
          shop.save(shop.terms(sends: true))
          shop.change { |books| books.save_customer(books.customer("c1").as(Customer).copy_with(email: "else@where.example")) }
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. The customer's email address changed since that was allowed."})
          shop.waiting("mail").should be_empty
          shop.save(shop.terms(sends: true), shop.repeating.revision)
          shop.repeating.sends_to.should eq "else@where.example"
        end
      end

      it "with another tax rate, which the draft has" do
        returning do |shop|
          DATABASE.with_connection(&.exec("UPDATE organizations SET sales_tax_bps = 800 WHERE id = $1", shop.office.org_id))
          shop.save(shop.terms(sends: true, tax_bps: 800))
          DATABASE.with_connection(&.exec("UPDATE organizations SET sales_tax_bps = 900 WHERE id = $1", shop.office.org_id))
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. The sales tax rate changed since it was set up."})
          shop.invoices[0].tax_bps.should eq 900
        end
      end

      it "above a limit that was lowered since, unless an owner allowed it" do
        returning do |shop|
          keeper = Companies.add_person(shop.office.org_id, "Bo Lind", "bo-#{shop.office.org_id}@office.example", AccessLevel::BOOKKEEPER)
          shop.save(shop.terms(sends: true), by: keeper)
          DATABASE.with_connection(&.exec("UPDATE organizations SET dual_approval_above_cents = 10000, auto_limit_cents = 0 WHERE id = $1", shop.office.org_id))
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. Above 100.00, only an owner may do this."})
          shop.invoices[0].number.should be_nil
          expect_raises(Refusal, "only an owner") { shop.save(shop.terms(sends: true), shop.repeating.revision, keeper) }
          shop.save(shop.terms(sends: true), shop.repeating.revision)
          shop.wait_until("2027-02-28")
          shop.invoices.map(&.state).should eq [InvoiceState::DRAFT, InvoiceState::ISSUED]
        end
      end

      it "when whoever allowed it may no longer do so" do
        returning do |shop|
          keeper = Companies.add_person(shop.office.org_id, "Bo Lind", "bo-#{shop.office.org_id}@office.example", AccessLevel::BOOKKEEPER)
          shop.save(shop.terms(sends: true), by: keeper)
          DATABASE.with_connection(&.exec("UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = $2", shop.office.org_id, keeper))
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. Bo Lind, who allowed that, may not do so any more."})
        end
      end

      it "with an account that was retired" do
        returning do |shop|
          items = [BEANS[0].copy_with(account: "4030")]
          shop.change { |books| Accounts::CreateService.new(books, shop.office.person_id, books.now).call("4030", "Repairs", nil) }
          shop.save(shop.terms(sends: true, items: items))
          shop.change { |books| Accounts::UpdateService.new(books, shop.office.person_id, books.now).call("4030", nil, true) }
          shop.work
          shop.outcome.should eq({InvoiceState::DRAFT, "This was not sent by itself. Repairs is retired, so what was for it is for Sales Revenue here."})
          shop.invoices[0].items[0].account.should be_nil
        end
      end
    end

    it "are written for nobody in a sample company" do
      company = Company.new
      company.send("/v1/repeating-invoices/r1", {revision: 0, terms: {customerId: "oakline", items: [{description: "Beans", quantity: 1, unitPrice: 100}], taxBps: 0, every: "MONTH", firstDay: "2026-12-24", sends: false}}, method: "PUT").status_code.should eq 200
      DATABASE.with_connection(&.query_one("SELECT count(*) FROM job_outbox WHERE org_id = $1 AND kind = 'repeating'", company.org_id, as: Int64)).should eq 0
    end
  end
end
