require "./spec_helper"
require "./support/office"

module Northstar::Specs
  private def self.told(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  private def self.told(answer : Azu::Testing::Response) : String
    JSON.parse(answer.body)["error"]["message"].as_s
  end

  # What typing in a bill sends.
  private def self.typed_bill(mark = "typed-#{Random::Secure.hex(6)}", **facts)
    {
      vendor: "Meridian Supply", number: "T-1", billDate: "2026-12-20", amount: 300_00, summary: "Repairs", typed: mark,
      lines: [{description: "Repairs", amount: 200_00, account: "5080"}, {description: "Paper", amount: 100_00, account: "5050"}],
    }.merge(facts)
  end

  private def self.type_in(company : Company, bill) : Azu::Testing::Response
    company.send("/v1/documents", {name: "Bill T-1", bill: bill})
  end

  # Does what the worker does with a document, up to where a bill would post by itself. Nil when there is nothing left to do.
  private def self.take_in(company : Company, response : Azu::Testing::Response) : Proposal
    response.status_code.should eq(200), response.body
    id = JSON.parse(response.body)["document"]["id"].as_s
    work = DATABASE.with_connection(&.query_one("SELECT max(id) FROM job_outbox WHERE org_id = $1", company.org_id, as: Int64))
    input = BillIntake::Input.new(company.org_id, id, work)
    BillIntake::Read.new.finish(input, last_try: true).should be_true
    BillIntake::Propose.new.propose(input)
    BillIntake::Post.new.post(input)
    Books.view(company.org_id) { |books| IncomingDocuments.new(books).find!(id).proposal_id.try { |found| books.proposal(found) } } || raise "No proposal"
  end

  describe "A bill that was typed in", tags: "part6" do
    # The same bill as data posts by itself, so nothing but its being typed stops this one.
    it "never posts by itself" do
      facts = {vendor: "Quill Office Supply", number: "Q-NEW", billDate: "2026-12-20", amount: 140_00, summary: "Paper", bankLast4: "3725",
               lines: [{description: "Paper", amount: 140_00, account: "5050"}]}
      company = Company.new
      take_in(company, type_in(company, facts)).status.should eq ProposalStatus::AUTO_APPLIED
      other = Company.new
      proposal = take_in(other, type_in(other, facts.merge(typed: "typed-1234")))
      {proposal.status, proposal.typed}.should eq({ProposalStatus::PENDING, true})
      found = Books.view(other.org_id) { |books| Assessor.new(books).assess(proposal) }
      found.doubts.should eq [Assessment::Doubt::Typed]
      found.passed.should_not contain "document"
    end

    it "is charged to what was typed, whatever the vendor's usual account is" do
      company = Company.new
      proposal = take_in(company, type_in(company, typed_bill))
      {proposal.account, proposal.split.try(&.map { |part| {part.account, part.amount} })}.should eq({"5080", [{"5080", 200_00_i64}, {"5050", 100_00_i64}]})
      {proposal.document.file_id, proposal.rationale, proposal.bank_last4}.should eq({nil, "Typed in by hand, without a document.", ""})
    end

    it "is due when the vendor's days are over, unless a day was given" do
      company = Company.new
      company.send("/v1/vendors", {id: "v-new", name: "Ada Quist", termsDays: 14}).status_code.should eq 200
      bill = typed_bill(vendor: "Whoever", vendorId: "v-new")
      due = ->(proposal : Proposal) { {proposal.vendor_id, Dates::WIRE.format(proposal.due_date)} }
      due.call(take_in(company, type_in(company, bill))).should eq({"v-new", "2027-01-03"})
      due.call(take_in(company, type_in(company, bill.merge(typed: "typed-other", number: "T-2", dueDate: "2026-12-31")))).should eq({"v-new", "2026-12-31"})
      due.call(take_in(company, type_in(company, typed_bill(vendor: "Somebody New", number: "T-3"))))[1].should eq "2027-01-19"
    end

    it "is one bill when it is sent twice, and can be typed again after it was rejected" do
      company = Company.new
      bill = typed_bill
      first = take_in(company, type_in(company, bill))
      take_in(company, type_in(company, bill)).id.should eq first.id
      company.send("/v1/proposals/#{first.id}/reject", {revision: first.revision, reason: "Wrong amount"}).status_code.should eq 200
      again = take_in(company, type_in(company, bill.merge(typed: "typed-again")))
      {again.id == first.id, again.status}.should eq({false, ProposalStatus::PENDING})
      company.send("/v1/proposals/#{again.id}/approve", {revision: again.revision}, actor: "tom").status_code.should eq 200
      # Typed by two people, it is stopped like any bill that came twice.
      twice = take_in(company, type_in(company, bill.merge(typed: "typed-by-tom")))
      Books.view(company.org_id) { |books| Assessor.new(books).assess(twice) }.stops.should contain Assessment::Stop::Duplicate
    end

    it "is not added twice when it was changed after the first answer got lost" do
      company = Company.new
      bill = typed_bill
      first = take_in(company, type_in(company, bill))
      told(type_in(company, bill.merge(summary: "Repairs of the roof"))).should eq "This bill was added already, as it was before. Change it in the queue."
      Books.view(company.org_id, &.proposal(first.id)).should eq first
    end

    it "has to be whole" do
      company = Company.new
      line = {description: "Repairs", amount: 300_00}
      {
        typed_bill(lines: [line])                                                                                                      => "Choose an account for each line.",
        typed_bill(lines: [line.merge(account: "5080")], amount: 301_00)                                                               => "The lines must come to the amount of the bill.",
        typed_bill(lines: [line.merge(account: "1010")])                                                                               => "A bill cannot be charged to Cash.",
        typed_bill(dueDate: "2026-12-19")                                                                                              => "The bill is due before its date.",
        typed_bill(vendorId: "v-0")                                                                                                    => "This vendor is not in these books.",
        typed_bill(vendor: "pay.evil.example")                                                                                         => "Give the vendor a name, without a link.",
        typed_bill(mark: "x")                                                                                                          => "This bill cannot be added again.",
        typed_bill(kind: "CREDIT")                                                                                                     => "A credit is written down under Add a credit.",
        typed_bill(lines: [{description: "a", amount: 400_00, account: "5080"}, {description: "b", amount: -100_00, account: "5080"}]) => "Each line must be above zero.",
      }.each { |bill, message| told(type_in(company, bill)).should eq message }
    end
  end

  # A company with a vendor who gets a form, in a year of its own making.
  private class Year
    getter office = Office.new
    getter owner = Visitor.new
    @bills = 0

    def initialize
      @owner.sign_in(@office.email)
      vendor("ada", "Ada Quist")
    end

    def vendor(id : String, name : String, form : String? = "SERVICES") : Nil
      @owner.command("/v1/vendors", {id: id, name: name, address: "1 Mill Lane\nSalem", email: "#{id}@quist.example"})[0].should eq 200
      @owner.command("/v1/vendors/#{id}/tax", {form: form, legalName: "#{name}, LLC"}, "PUT")[0].should eq 200 if form
    end

    # A bill of its own, paid on that day. Written past the services, because those know no other day than today.
    def paid(vendor : String, on : String, amount : Int32, account = "5040", by_card : Bool? = nil, returned_on : String? = nil, bank_line : String? = nil) : Nil
      Books.change(@office.org_id) do |books|
        id = "b-#{@bills += 1}"
        day = Dates.read(on)
        entry = JournalPoster.new(books, @office.person_id, books.now).post EntryDraft.new(
          posting_date: Dates.of(books.now), source: Source.new(type: SourceType::BILL, id: id), description: "Spec",
          lines: [JournalLine.debit(account, amount.to_i64), JournalLine.credit("2010", amount.to_i64)], idempotency_key: id)
        books.add_bill Bill.new(id: id, vendor_id: vendor, number: id, bill_date: day, due_date: day, amount: amount.to_i64, paid: amount.to_i64, account: account,
          voided: false, entry_id: entry.id, proposal_id: nil, revision: 1)
        books.add_bill_payment BillPayment.new(id: "p-#{id}", bill_id: id, on: day, amount: amount.to_i64, entry_id: entry.id, bank_line_id: bank_line,
          returned_on: returned_on.try { |back| Dates.read(back) }, by_card: by_card)
      end
    end

    # A line of the bank that was matched as `kind`.
    def bank_line(id : String, on : String, kind : String) : Nil
      Specs.sql("INSERT INTO bank_lines (org_id, id, on_date, description, amount_cents, revision, match) VALUES ($1, $2, $3::text::date, 'ACH', -70, 2, jsonb_build_object('how', jsonb_build_object('kind', $4::text)))", @office.org_id, id, on, kind)
    end

    def total(vendor : String, year : Int32) : {Int64, Int64}?
      found = @owner.get("/v1/vendor-totals?year=#{year}")[1]["vendors"].as_a.find(&.["vendorId"].== vendor)
      {found["paid"].as_i64, found["byCard"].as_i64} if found
    end

    def file(year = 2026, by = @owner, password = PASSWORD, code : String? = nil) : Azu::Testing::Response
      by.client.request("POST", "/v1/vendor-tax-files", headers: {"X-Requested-With" => "northstar"}, json: {year: year, password: password, code: code})
    end
  end

  describe "What a vendor was paid in a year", tags: "part6" do
    it "goes by the day of the payment, without what came back" do
      year = Year.new
      year.paid("ada", "2025-12-31", 1)
      year.paid("ada", "2026-01-01", 20)
      year.paid("ada", "2026-12-31", 300)
      year.paid("ada", "2027-01-01", 4000)
      year.paid("ada", "2026-12-30", 50_000, returned_on: "2027-01-04")
      year.paid("ada", "2026-05-05", 600, by_card: true)
      [2025, 2026, 2027].map { |each| year.total("ada", each) }.should eq [{1, 0}, {920, 600}, {4000, 0}]
      year.owner.get("/v1/vendors/ada/payments?year=2026")[1]["payments"].as_a.map(&.["on"].as_s).should eq %w[2026-01-01 2026-05-05 2026-12-31]
      year.owner.get("/v1/vendor-totals?year=1")[0].should eq 422
    end

    it "goes by the bank's day for what was matched to a bill after its month was locked" do
      year = Year.new
      year.bank_line("late", "2026-12-30", "bills")
      year.bank_line("check", "2026-12-31", "clearing")
      year.paid("ada", "2027-01-20", 70, bank_line: "late")
      year.paid("ada", "2027-01-20", 5, bank_line: "check")
      [2026, 2027].map { |each| year.total("ada", each) }.should eq [{70, 0}, {5, 0}]
      year.owner.get("/v1/vendors/ada/payments?year=2026")[1]["payments"].as_a.map(&.["on"].as_s).should eq %w[2026-12-30]
    end

    it "leaves out what one marks as paid by card, and takes it back" do
      year = Year.new
      year.paid("ada", "2026-05-05", 600)
      mark = ->(by_card : Bool) { year.owner.command("/v1/bills/b-1/payments/p-b-1/card", {byCard: by_card}, "PUT")[1]["payment"]["byCard"]?.try(&.as_bool) }
      mark.call(true).should be_true
      year.total("ada", 2026).should eq({600, 600})
      mark.call(false).should be_nil
      year.total("ada", 2026).should eq({600, 0})
    end
  end

  describe "A vendor's tax number", tags: "part6" do
    it "is accepted only as one that can exist, for a vendor who gets a form" do
      year = Year.new
      year.vendor("bo", "Bo Fern", form: nil)
      enter = ->(vendor : String, number : String, kind : String) { year.owner.send("/v1/vendors/#{vendor}/tax-number", {number: number, kind: kind}, "PUT") }
      told(enter.call("bo", "123-45-6789", "PERSON")).should eq({422, "Choose first which form this vendor gets."})
      ["000-12-3456", "666-12-3456", "123-00-4567", "123-45-0000", "12345678a"].each do |number|
        told(enter.call("ada", number, "PERSON")).should eq({422, "This is not a tax number of a person. It has 9 digits."})
      end
      told(enter.call("ada", "00-1234567", "BUSINESS")).should eq({422, "This is not a tax number of a business. It has 9 digits."})
      answer = enter.call("ada", "12-3456789", "BUSINESS")
      {answer[0], answer[1]["vendor"]["taxNumberKind"], answer[1]["vendor"]["taxNumberLast4"]}.should eq({200, "BUSINESS", "6789"})
      enter.call("ada", "912 70 1234", "PERSON")[1]["vendor"]["taxNumberLast4"].should eq "1234"
    end

    it "is gone with the form, or when it is removed" do
      year = Year.new
      kept = -> { Books.view(year.office.org_id) { |books| books.vendor("ada").try { |vendor| {books.tax_number(vendor), vendor.tax_number_last4} } } }
      enter = -> { year.owner.send("/v1/vendors/ada/tax-number", {number: "123456789", kind: "PERSON"}, "PUT")[0].should eq 200 }
      enter.call
      kept.call.should eq({"123456789", "6789"})
      year.owner.command("/v1/vendors/ada/tax", {legalName: "Ada"}, "PUT")[1]["vendor"]["taxNumberLast4"]?.should be_nil
      kept.call.should eq({nil, nil})
      year.owner.command("/v1/vendors/ada/tax", {form: "RENT"}, "PUT")
      enter.call
      year.owner.send("/v1/vendors/ada/tax-number", method: "DELETE")[0].should eq 200
      kept.call.should eq({nil, nil})
    end

    it "is nowhere in the open: not in an answer, a log or any table" do
      logged = IO::Memory.new
      ::Log.setup(:trace, ::Log::IOBackend.new(logged, dispatcher: :sync))
      year = Year.new
      year.paid("ada", "2026-05-05", 200_000)
      answers = [year.owner.send("/v1/vendors/ada/tax-number", {number: "923-45-6781", kind: "PERSON"}, "PUT")]
      answers << year.owner.send("/v1/vendors/ada/tax-number", {number: "923-45-67812", kind: "PERSON"}, "PUT")
      answers << year.owner.command("/v1/vendors/ada", {phone: "555 0142"}, "PUT")
      %w[/v1/books /v1/vendor-totals?year=2026 /v1/vendors/ada/payments?year=2026 /v1/activity].each { |path| answers << year.owner.get(path) }
      year.file.status_code.should eq 200
      open = /923-?45-?6781/
      answers.each(&.[1].to_json.should_not(match(open)))
      logged.to_s.should_not match(open)
      tables = DATABASE.with_connection(&.query_all("SELECT quote_ident(table_name) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE'", as: String))
      tables.size.should be > 40
      tables.each do |table|
        DATABASE.with_connection(&.query_one("SELECT count(*) FROM #{table} t WHERE t::text ~ '923-?45-?6781'", as: Int64)).should eq(0), table
      end
    ensure
      ::Log.setup(:none)
    end

    it "leaves behind who entered and who removed it, without a digit" do
      year = Year.new
      2.times { year.owner.send("/v1/vendors/ada/tax-number", {number: "123456789", kind: "PERSON"}, "PUT") }
      year.owner.send("/v1/vendors/ada/tax-number", method: "DELETE")
      # Nothing is there any more, so there is nothing to remove.
      year.owner.send("/v1/vendors/ada/tax-number", method: "DELETE")
      year.owner.send("/v1/vendors/ada/tax-number", {number: "123456789", kind: "PERSON"}, "PUT")
      year.owner.command("/v1/vendors/ada/tax", {form: "NONE"}, "PUT")
      rows = DATABASE.with_connection(&.query_all("SELECT vendor_id, removed, changed_by FROM vendor_tax_changes WHERE org_id = $1 ORDER BY id", year.office.org_id, as: {String, Bool, String}))
      rows.should eq [false, false, true, false, true].map { |removed| {"ada", removed, year.office.person_id} }
      Grants::NEVER_CHANGED.should contain "vendor_tax_changes"
    end

    it "opens for no other vendor" do
      year = Year.new
      year.vendor("bo", "Bo Fern")
      year.owner.send("/v1/vendors/ada/tax-number", {number: "123456789", kind: "PERSON"}, "PUT")
      Specs.sql("INSERT INTO vendor_tax_numbers SELECT org_id, 'bo', sealed, entered_by, entered_at FROM vendor_tax_numbers WHERE org_id = $1", year.office.org_id)
      expect_raises(Sealed::Broken) { Books.view(year.office.org_id) { |books| books.vendor("bo").try { |vendor| books.tax_number(vendor) } } }
    end
  end

  describe "The file with full tax numbers", tags: "part6" do
    it "holds those who reach the limit, and is written down" do
      year = Year.new
      %w[less card none].each { |id| year.vendor(id, "Vendor #{id}", id == "none" ? "NONE" : "SERVICES") }
      %w[ada less card].each { |id| year.owner.send("/v1/vendors/#{id}/tax-number", {number: "12-3456789", kind: "BUSINESS"}, "PUT")[0].should eq 200 }
      year.paid("ada", "2026-05-05", 200_000)
      year.paid("less", "2026-05-05", 199_999)
      year.paid("card", "2026-05-05", 199_999)
      year.paid("card", "2026-05-06", 1, by_card: true)
      year.paid("none", "2026-05-05", 900_000)
      response = year.file
      response.headers["Cache-Control"].should eq "private, no-store"
      response.body.lines[1..].should eq [%("2026","1099-NEC","Ada Quist, LLC","Ada Quist","12-3456789","a business","1 Mill Lane, Salem","ada@quist.example","2000.00","0.00","0.00","yes")]
      files = Books.view(year.office.org_id, &.tax_files(5))
      files.map { |file| {file.year, file.vendors, file.made_by} }.should eq [{2026, 1, year.office.person_id}]
      Grants::NEVER_CHANGED.should contain "vendor_tax_files"
      shown = year.owner.get("/v1/vendor-tax-files")
      shown[1].as_a.map { |file| {file["year"], file["vendors"], file["madeBy"]} }.should eq [{2026, 1, year.office.person_id}]
      bookkeeper = Visitor.new.tap(&.sign_in(year.office.add("Bo", AccessLevel::BOOKKEEPER)[1]))
      bookkeeper.get("/v1/vendor-tax-files")[0].should eq 403
      told({year.file(2025).status_code, JSON.parse(year.file(2025).body)}).should eq({422, "No vendor who gets a form reached the limit in 2025."})
    end

    it "needs an owner, their password and their code" do
      year = Year.new
      year.paid("ada", "2026-05-05", 200_000)
      [AccessLevel::BOOKKEEPER, AccessLevel::VIEWER].each do |access|
        other = Visitor.new.tap(&.sign_in(year.office.add("Bo", access)[1]))
        year.file(by: other).status_code.should eq 403
      end
      year.file(password: "not the password").status_code.should eq 401
      secret = year.owner.send("/v1/two-step/secret")[1]["secret"].as_s
      code = OneTimeCodes.code_for(OneTimeCodes.decode(secret), OneTimeCodes.step_at(Time.utc))
      codes = year.owner.send("/v1/two-step", {password: PASSWORD, secret: secret, code: code})[1]["codes"].as_a.map(&.as_s)
      year.file.body.should contain "code_required"
      year.file(code: "aaaa-aaaa-aaaa-aaaa").body.should contain "wrong_code"
      Books.view(year.office.org_id, &.tax_files(5)).should be_empty
      year.file(code: codes[0]).status_code.should eq 200
      year.file(code: codes[0]).body.should contain "wrong_code"
    end

    it "is not given to somebody whose password or codes changed while they waited" do
      year = Year.new
      year.paid("ada", "2026-05-05", 200_000)
      answer = Channel(Azu::Testing::Response).new(1)
      Books.change(year.office.org_id) do
        spawn { answer.send year.file }
        # It has seen the old password once it waits for the books.
        waiting = "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
        200.times { DATABASE.with_connection(&.query_one(waiting, as: Int64)) > 0 ? break : sleep(20.milliseconds) }
        Specs.sql("UPDATE logins SET password_digest = 'another' WHERE org_id = $1", year.office.org_id)
      end
      told(answer.receive).should eq "Your password or your codes changed a moment ago. Try again."
      Books.view(year.office.org_id, &.tax_files(5)).should be_empty
    end

    it "is not offered in a sample" do
      company = Company.new
      company.send("/v1/vendor-tax-files", {year: 2026, password: PASSWORD}).body.should contain "wrong_state"
    end
  end
end
