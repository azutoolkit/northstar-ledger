require "./spec_helper"
require "./support/office"

# The rules that keep money from going to the wrong account, or out twice. The interface shows them; here they hold.
module Northstar::Specs
  private def self.facts(**changes) : BillFacts
    BillFacts.new(
      vendor: "Brightline Freight", number: "BF-91900", bill_date: Time.utc(2026, 12, 23), due_date: nil, amount: 65_000_i64,
      lines: [DocumentLine.new(description: "Deliveries", amount: 65_000_i64)], bank_last4: "4402", purchase_order: nil, account: nil, summary: "Deliveries",
    ).copy_with(**changes)
  end

  # Adds a bill the way the worker does, and lets the agent post it when nothing speaks against it.
  private def self.arrive(company : Company | Office, bill : BillFacts, added_by : String = "tom") : Proposal
    Books.change(company.org_id) do |books|
      file = IncomingDocuments::Content.of("%PDF-#{Random::Secure.hex}".to_slice).as(IncomingDocuments::Content)
      document = IncomingDocuments.new(books).add("bill.pdf", file, bill, added_by)
      proposal = Documents::ProposeService.new(books, books.now).call(document, bill)
      Proposals::PostAutomaticallyService.new(books, books.agent(Documents::ProposeService::AGENT).id, books.now).call(proposal.id)
      books.proposal(proposal.id).as(Proposal)
    end
  end

  private def self.judged(company : Company, id : String) : Assessment
    Books.change(company.org_id) { |books| Assessor.new(books).assess(books.proposal(id).as(Proposal)) }
  end

  private def self.decide(company : Company, proposal : Proposal, actor : String, bank_verified : Bool = false) : String
    revision = company.books["proposals"].as_a.find! { |each| each["id"] == proposal.id }["revision"]
    answer = JSON.parse(company.send("/v1/proposals/#{proposal.id}/approve", {revision: revision, bankVerified: bank_verified}, actor: actor).body)
    (answer["kind"]? || answer["error"]["code"]).as_s
  end

  private def self.digits(company : Company, vendor : String = "brightline") : JSON::Any
    company.books["vendors"].as_a.find! { |each| each["id"] == vendor }["bankLast4"]
  end

  private def self.vendor_of(company : Company, name : String) : String
    arrive(company, facts(vendor: name, number: Random::Secure.hex(4), bank_last4: nil)).vendor_id
  end

  describe "A usual bill" do
    it "posts by itself" do
      arrive(Company.new, facts).status.should eq(ProposalStatus::AUTO_APPLIED)
    end

    {
      "names no bank account"                 => {facts(bank_last4: nil), Assessment::Doubt::NoAccount},
      "has the number of a known one, nearly" => {facts(number: "bf 91388"), Assessment::Doubt::SimilarBill},
      "has the amount and day of a known one" => {facts(amount: 64_285_i64, bill_date: Time.utc(2026, 12, 3), lines: [DocumentLine.new(description: "x", amount: 64_285_i64)]), Assessment::Doubt::SimilarBill},
    }.each do |what, (bill, doubt)|
      it "waits for a person when it #{what}" do
        company = Company.new
        proposal = arrive(company, bill)
        proposal.status.should eq(ProposalStatus::PENDING)
        judged(company, proposal.id).doubts.should eq([doubt])
      end
    end

    it "waits for a person when one like it was rejected" do
      company = Company.new
      first = arrive(company, facts(bank_last4: nil))
      company.send("/v1/proposals/#{first.id}/reject", {revision: 1, reason: "Not ours"}).status_code.should eq(200)
      second = arrive(company, facts(number: "BF 91900"))
      second.status.should eq(ProposalStatus::PENDING)
      judged(company, second.id).doubts.should eq([Assessment::Doubt::SimilarProposal])
      company.open_books["proposals"].as_a.map(&.["id"].as_s).should contain(first.id)
    end
  end

  describe "A bill for several accounts" do
    lines = ->(boxes : String?, chair : String?) do
      [DocumentLine.new(description: "Boxes", amount: 45_000_i64, account: boxes), DocumentLine.new(description: "Chair", amount: 25_000_i64, account: chair), DocumentLine.new(description: "Discount", amount: -5_000_i64, account: chair)]
    end
    parts = [Part.new(account: "5050", amount: 45_000_i64), Part.new(account: "1510", amount: 20_000_i64)]
    split = ->(one : Int32, other : Int32, account : String) { [{account: "5050", amount: one}, {account: account, amount: other}] }

    it "is proposed for a new vendor when every line has an account, and never posts by itself" do
      company = Company.new
      proposal = arrive(company, facts(vendor: "Oak & Paper", lines: lines.call("5050", "1510")))
      {proposal.status, proposal.account, proposal.split}.should eq({ProposalStatus::PENDING, "5050", parts})
      judged(company, proposal.id).doubts.should contain(Assessment::Doubt::Split)
      arrive(company, facts(vendor: "Pine & Paper", lines: lines.call("5050", "5050"))).split.should be_nil
      arrive(company, facts(vendor: "Elm & Paper", lines: lines.call("5050", nil), account: "5010")).terms.should eq(ProposalTerms.new(amount: 65_000_i64, account: "5010", posting_date: Time.utc(2026, 12, 23), due_date: Time.utc(2027, 1, 22)))
      arrive(company, facts(vendor: "Ash & Paper", amount: 65_001_i64, lines: lines.call("5050", "1510"))).split.should be_nil
    end

    it "keeps a vendor's usual account" do
      arrive(Company.new, facts(lines: lines.call("5050", "1510"))).split.should be_nil
    end

    it "debits each account with its part, and is judged against the parts of the last one" do
      company = Company.new
      proposal = arrive(company, facts(vendor: "Oak & Paper", bank_last4: nil))
      send = ->(body : Array(NamedTuple(account: String, amount: Int32)), revision : Int32) do
        terms = {amount: 65_000, account: "5010", postingDate: "2026-12-23", dueDate: "2027-01-22", split: body}
        JSON.parse(company.send("/v1/proposals/#{proposal.id}/approve", {revision: revision, terms: terms}).body)
      end
      {
        split.call(45_000, 20_001, "1510") => "The parts must come to the amount of the bill.",
        split.call(65_000, 0, "1510")      => "Each part must be above zero.",
        split.call(45_000, 20_000, "2010") => "A bill cannot be charged to Accounts Payable.",
      }.each { |body, told| send.call(body, 1)["error"]["message"].should eq(told) }
      send.call(split.call(1, 1, "1510") * 11, 1)["error"]["message"].should eq("A bill can be split over at most 20 accounts.")

      posted = send.call(split.call(45_000, 20_000, "1510"), 1)
      posted["entry"]["lines"].as_a.map { |line| {line["account"], line["debit"], line["credit"]} }.should eq([{"5050", 45_000, 0}, {"1510", 20_000, 0}, {"2010", 0, 65_000}])
      Books::CheckService.problems(company.org_id).should be_empty
      again = arrive(company, facts(vendor: "Oak & Paper", number: "BF-91901", bank_last4: nil))
      judged(company, again.id).passed.should_not contain("account")
      expect_raises(Exception, "is posted") { Specs.sql("UPDATE bills SET split = NULL WHERE org_id = $1 AND split IS NOT NULL", company.org_id) }
    end

    it "loses an earlier approval when its parts change" do
      company = Company.new
      proposal = arrive(company, facts(vendor: "Oak & Paper", amount: 6_500_000_i64, bank_last4: nil))
      terms = {amount: 6_500_000, account: "5050", postingDate: "2026-12-23", dueDate: "2027-01-22"}
      approve = ->(actor : String, revision : Int32, first : Int32) do
        body = {revision: revision, terms: terms.merge({split: split.call(first, 6_500_000 - first, "1510")})}
        JSON.parse(company.send("/v1/proposals/#{proposal.id}/approve", body, actor: actor).body)
      end
      approve.call("tom", 1, 4_500_000)["kind"].should eq("awaiting_second")
      changed = approve.call("elena", 2, 4_500_001)
      {changed["kind"], changed["proposal"]["approvals"].as_a.map(&.["by"])}.should eq({"awaiting_second", ["elena"]})
      approve.call("tom", 3, 4_500_001)["kind"].should eq("posted")
    end
  end

  describe "Changed bank details" do
    it "need two people at any amount, and go when the bill is taken back" do
      company = Company.new
      small = arrive(company, facts(amount: 100_i64, bank_last4: "7731"))
      decide(company, small, "tom").should eq("bank_unverified")
      decide(company, small, "tom", bank_verified: true).should eq("awaiting_second")
      digits(company).should eq("4402")
      decide(company, small, "tom", bank_verified: true).should eq("same_approver")
      decide(company, small, "elena").should eq("posted")
      digits(company).should eq("7731")
      revision = company.books["proposals"].as_a.find! { |each| each["id"] == small.id }["revision"]
      company.send("/v1/proposals/#{small.id}/undo", {revision: revision}, actor: "tom").status_code.should eq(200)
      digits(company).should eq("4402")
    end

    it "need two people again when a vendor's first account was taken back" do
      company = Company.new
      sql "UPDATE vendors SET bank_last4 = '' WHERE org_id = $1 AND id = 'brightline'", company.org_id
      one = arrive(company, facts(number: "1"))
      decide(company, one, "elena", bank_verified: true).should eq("posted")
      two = arrive(company, facts(number: "2", bill_date: Time.utc(2026, 12, 22)))
      revision = company.books["proposals"].as_a.find! { |each| each["id"] == one.id }["revision"]
      company.send("/v1/proposals/#{one.id}/undo", {revision: revision}, actor: "tom").status_code.should eq(200)
      digits(company).should eq("")
      two.status.pending?.should be_false
      swapped = arrive(company, facts(number: "3", bank_last4: "9999"))
      decide(company, swapped, "tom", bank_verified: true).should eq("awaiting_second")
    end

    it "need one where nobody else may approve" do
      company = Company.new
      sql "UPDATE people SET left_at = now() WHERE org_id = $1 AND id = 'tom'", company.org_id
      decide(company, arrive(company, facts(bank_last4: "7731"), "elena"), "elena", bank_verified: true).should eq("posted")
    end
  end

  describe "Two people with accounts of their own" do
    office_of_two = -> do
      office = Office.new
      _, email = office.add("Tom", AccessLevel::BOOKKEEPER)
      {office, Visitor.new.tap(&.sign_in(office.email)), Visitor.new.tap(&.sign_in(email))}
    end

    it "are both needed for a new bank account, and one of them cannot play the other" do
      office, owner, tom = office_of_two.call
      approve = ->(who : Visitor, bill : Proposal, revision : Int32) do
        status, answer = who.command("/v1/proposals/#{bill.id}/approve", {revision: revision, bankVerified: true})
        {status, (answer["kind"]? || answer["error"]["code"]).as_s}
      end
      first = arrive(office, facts, office.person_id)
      approve.call(owner, first, 1).should eq({200, "posted"})
      changed = arrive(office, facts(number: "BF-2", bill_date: Time.utc(2026, 12, 1), bank_last4: "7731"), office.person_id)
      approve.call(tom, changed, 1).should eq({200, "awaiting_second"})
      headers = {"X-Requested-With" => "northstar", "Idempotency-Key" => Random::Secure.hex(8), "X-Northstar-Person" => office.person_id}
      tom.send("/v1/proposals/#{changed.id}/approve", {revision: 2, bankVerified: true}, headers: headers).first.should eq(401)
      approve.call(tom, changed, 2).should eq({422, "same_approver"})
      approve.call(owner, changed, 2).should eq({200, "posted"})
    end

    it "do not have the same limits without a bill" do
      _, owner, tom = office_of_two.call
      owner.command("/v1/policy", {dualApprovalAbove: 10_000}, method: "PUT").first.should eq(200)
      tom.command("/v1/customers", {id: "c-1", name: "Harbor Inn", termsDays: 14}).first.should eq(200)
      day = Dates.of(Time.utc).to_s("%F")
      terms = {customerId: "c-1", issueDate: day, dueDate: day, taxBps: 0, items: [{description: "Bags", quantity: 1, unitPrice: 30_000}]}
      tom.command("/v1/invoices/i-1/finalize", {revision: 0, terms: terms}).first.should eq(200)
      tom.command("/v1/invoices/i-1/credits", {revision: 1, amount: 10_000, reason: "Torn"}).first.should eq(200)
      tom.command("/v1/invoices/i-2/finalize", {revision: 0, terms: terms}).first.should eq(200)
      [{"i-1/credits", {revision: 2, amount: 1, reason: "Torn"}}, {"i-2/void", {revision: 1}}].each do |what, body|
        status, answer = tom.command("/v1/invoices/#{what}", body)
        {what, status, answer["error"]["code"].as_s}.should eq({what, 403, "not_allowed"})
      end
      owner.command("/v1/invoices/i-1/credits", {revision: 2, amount: 1, reason: "Torn"}).first.should eq(200)
    end
  end

  describe "Writing off" do
    it "counts what was credited before against the limit" do
      company = Company.new
      company.send("/v1/policy", {dualApprovalAbove: 10_000}, method: "PUT").status_code.should eq(200)
      terms = {customerId: "halcyon", issueDate: "2026-12-01", dueDate: "2026-12-02", taxBps: 0, items: [{description: "Bags", quantity: 1, unitPrice: 20_000}]}
      company.send("/v1/invoices/i-3/finalize", {revision: 0, terms: terms}, actor: "tom").status_code.should eq(200)
      company.send("/v1/invoices/i-3/credits", {revision: 1, amount: 10_000, reason: "Torn"}, actor: "tom").status_code.should eq(200)
      company.send("/v1/invoices/i-3/write-off", {revision: 2}, actor: "tom").status_code.should eq(403)
      company.send("/v1/invoices/i-3/write-off", {revision: 2}).status_code.should eq(200)
    end
  end

  describe "Many bills from one person" do
    it "need somebody else once they pass the limit together" do
      company = Company.new
      company.send("/v1/policy", {dualApprovalAbove: 180_000}, method: "PUT").status_code.should eq(200)
      # With the sample's own bill from the same person, these come to more.
      arrive(company, facts(number: "S-1")).status.should eq(ProposalStatus::AUTO_APPLIED)
      second = arrive(company, facts(number: "S-2", bill_date: Time.utc(2026, 12, 22)))
      second.status.should eq(ProposalStatus::PENDING)
      judged(company, second.id).second_person.should eq(Assessment::SecondPerson::Own)
      decide(company, second, "tom").should eq("awaiting_second")
      decide(company, second, "elena").should eq("posted")
      third = arrive(company, facts(number: "S-3", bill_date: Time.utc(2026, 12, 21)))
      decide(company, third, "elena").should eq("posted")
    end
  end

  describe "Bills one person spreads over vendors" do
    bring = ->(company : Company, name : String, number : String) do
      arrive(company, facts(vendor: name, number: number, amount: 90_000_i64, bank_last4: nil, lines: [DocumentLine.new(description: "Work", amount: 90_000_i64)]))
    end

    it "need somebody else once they pass the limit together, until that person knows the vendors" do
      company = Company.new
      # The sample's own bill from this person counts too: nobody has approved one of its vendor.
      company.send("/v1/policy", {dualApprovalAbove: 250_000}, method: "PUT").status_code.should eq(200)
      ["Arden Works", "Birch Works"].each { |name| decide(company, bring.call(company, name, "#{name}-1"), "tom").should eq("posted") }
      third = bring.call(company, "Cedar Works", "C-1")
      judged(company, third.id).second_person.should eq(Assessment::SecondPerson::Spread)
      decide(company, third, "tom").should eq("awaiting_second")
      decide(company, third, "elena").should eq("posted")
      # Elena knows this one now, so it counts on its own.
      decide(company, bring.call(company, "Cedar Works", "C-2"), "tom").should eq("posted")
      judged(company, bring.call(company, "Dogwood Works", "D-1").id).second_person.should eq(Assessment::SecondPerson::Spread)
      judged(company, bring.call(company, "Cedar Works", "C-3").id).second_person.should eq(Assessment::SecondPerson::Own)

      # The interface is sent what it takes to say the same, and none of it where only one person may approve.
      new_one = bring.call(company, "Elm Works", "E-1").id
      sent = -> { Books::Selection.new(company.org_id).tap(&.add_in_full(Books::Selection::List::Proposals, [new_one])).chosen[Books::Selection::List::Proposals] }
      sent.call.should contain(third.id)
      sent.call.size.should be > 3
      sql "UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = 'elena'", company.org_id
      sent.call.should eq(Set{new_one})
      judged(company, new_one).second_person.should be_nil
    end
  end

  describe "A vendor's name" do
    it "is one name however it is written" do
      company = Company.new
      vendor_of(company, "BRIGHTLINE FREIGHT, INC.").should eq("brightline")
      vendor_of(company, "山田商店").should eq(vendor_of(company, " 山田商店 "))
    end

    it "is another one in other letters, or for another kind of company" do
      company = Company.new
      ["山田商店", "佐藤商店", "Кофе Дом", "★", "☆"].map { |name| vendor_of(company, name) }.uniq!.size.should eq(5)
      inc = vendor_of(company, "Acme Inc")
      llc = arrive(company, facts(vendor: "Acme LLC", bank_last4: nil))
      llc.vendor_id.should_not eq(inc)
      judged(company, llc.id).doubts.should contain(Assessment::Doubt::SimilarVendor)
      # It could be either of them.
      vendor_of(company, "Acme").should_not eq(inc)
    end
  end

  describe "A posting key" do
    it "never stands for two things" do
      company = Company.new
      Books.change(company.org_id) do |books|
        poster = JournalPoster.new(books, "elena", books.now)
        draft = EntryDraft.new(
          posting_date: Dates.of(books.now), source: Source.new(type: SourceType::BANK, id: "x"), description: "One",
          lines: [JournalLine.debit("5100", 100_i64), JournalLine.credit("1010", 100_i64)], idempotency_key: "the-key",
        )
        poster.post(draft).should eq(poster.post(draft))
        expect_raises(Refusal, "Something else") { poster.post(draft.copy_with(description: "Two")) }
      end
    end
  end

  describe "The two sides of the number rule" do
    it "leave out the same characters" do
      ["INV-2041", "inv 2041", "Nº 12–4", "№ 7", "ÄB/9", "#", "１２３", "a_b.c·d"].each do |number|
        there = DATABASE.with_connection(&.query_one("SELECT plain_number($1)", number, as: String))
        there.should eq(Names.number(number))
      end
    end
  end
end
