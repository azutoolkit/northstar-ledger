require "./spec_helper"
require "./support/office"

# What a vendor owes back: how it gets into the books, what it may pay, and what cannot happen to it any more.
module Northstar::Specs
  private def self.credit(company : Company, id : String = "vc-1", actor : String = "elena", **changes) : JSON::Any
    body = {id: id, vendorId: "brightline", number: "CR-1", on: "2026-12-10", amount: 10_000, account: "5030", reason: "Late delivery"}.merge(changes)
    JSON.parse(company.send("/v1/vendor-credits", body, actor: actor).body)
  end

  private def self.told(answer : JSON::Any) : String
    answer.dig?("error", "message").try(&.as_s) || "done"
  end

  private def self.use(company : Company, bill_id : String, amount : Int32, id : String = "vc-1") : JSON::Any
    JSON.parse(company.send("/v1/vendor-credits/#{id}/uses", {revision: found(company, "vendorCredits", id)["revision"], billId: bill_id, amount: amount}).body)
  end

  private def self.take_back(company : Company, id : String = "vc-1") : JSON::Any
    credit = found(company, "vendorCredits", id)
    JSON.parse(company.send("/v1/vendor-credits/#{id}/uses/#{credit["uses"][0]["id"]}/take-back", {revision: credit["revision"]}).body)
  end

  private def self.found(company : Company, list : String, id : String) : JSON::Any
    company.books[list].as_a.find!(&.["id"].==(id))
  end

  # A bill of this vendor that is owed, and one of another.
  private def self.open_bill(company : Company, own : Bool = true) : JSON::Any
    company.books["bills"].as_a.find! do |bill|
      !bill["voided"].as_bool && bill["paid"] == 0 && !bill["credited"]? && (bill["vendorId"] == "brightline") == own
    end
  end

  private def self.payable(company : Company) : Int64
    company.books["journal"].as_a.flat_map(&.["lines"].as_a).select(&.["account"].==("2010")).sum { |line| line["debit"].as_i64 - line["credit"].as_i64 }
  end

  private def self.problems(company : Company) : Array(String)
    Books::CheckService.problems(company.org_id)
  end

  describe "A credit that is typed in", tags: "part6" do
    it "takes from what is owed, on the account it was bought on" do
      company = Company.new
      before = payable(company)
      posted = credit(company)
      posted["entry"]["lines"].as_a.map { |line| {line["account"], line["debit"], line["credit"]} }.should eq([{"2010", 10_000, 0}, {"5030", 0, 10_000}])
      {posted["entry"]["source"]["type"], posted["entry"]["postingDate"]}.should eq({"VENDOR_CREDIT", "2026-12-10"})
      payable(company).should eq(before + 10_000)
      problems(company).should be_empty
    end

    it "is refused when it says too little, or something that cannot be" do
      company = Company.new
      credit(company)
      told(credit(company, "vc-2", vendorId: "gone")).should eq("This vendor does not exist.")
      told(credit(company, "vc-2", number: " ")).should eq("Enter the credit's number, up to 60 characters.")
      told(credit(company, "vc-2", number: "9", reason: "x" * 201)).should eq("Say what the credit is for, in up to 200 characters.")
      told(credit(company, "vc-2", number: "9", amount: 0)).should eq("The amount must be above zero.")
      told(credit(company, "vc-2", number: "9", account: "2010")).should eq("A credit cannot be charged to Accounts Payable.")
      told(credit(company, "vc-2", number: "9", on: "2099-01-01")).should eq("A credit cannot be dated in the future.")
      told(credit(company, "vc-2", number: "cr-1")).should eq("Credit CR-1 is already in the books.")
      told(credit(company, number: "9")).should eq("This credit cannot be entered again.")
      told(credit(company, "credit-p1-r1", number: "9")).should eq("This credit cannot be entered again.")
    end

    it "is for an owner above the limit" do
      company = Company.new
      told(credit(company, actor: "tom", amount: 1_000_001)).should contain("only an owner may do this")
      told(credit(company, actor: "tom", amount: 1_000_000)).should eq("done")
      told(credit(company, "vc-2", number: "CR-2", amount: 1_000_001)).should eq("done")
    end

    it "counts with the others of its vendor from the last 30 days, whoever typed them" do
      company = Company.new
      told(credit(company, actor: "tom", amount: 600_000)).should eq("done")
      second = -> { told(credit(company, "vc-2", number: "CR-2", amount: 400_001, actor: "tom")) }
      second.call.should contain("only an owner may do this")
      told(credit(company, "vc-3", vendorId: "quill", number: "CR-3", amount: 600_000, actor: "tom")).should eq("done")
      since = ->(from : Time::Span) { Books.view(company.org_id) { |books| books.credits_typed_since("brightline", books.now + from) } }
      {since.call(-1.day), since.call(1.day)}.should eq({600_000, 0})
    end

    it "keeps the day on its paper when that month is locked" do
      posted = credit(Company.new, on: "2026-11-20")
      {posted["credit"]["on"], posted["entry"]["postingDate"]}.should eq({"2026-11-20", "2026-12-24"})
    end

    it "pays out no money that came before it" do
      company = Company.new
      credit(company, on: "2026-12-22", amount: 64_000)
      how = {kind: "refunded", allocations: [{creditId: "vc-1", amount: 64_000}]}
      told(JSON.parse(company.send("/v1/bank-lines/line-40/match", {revision: 1, how: how}).body)).should eq("Credit CR-1 is dated after this money came.")
    end

    it "does not let several of them explain a large deposit without an owner" do
      company = Company.new
      credit(company, amount: 32_000)
      credit(company, "vc-2", vendorId: "quill", number: "CR-2", amount: 32_000)
      sql "UPDATE organizations SET dual_approval_above_cents = 50000 WHERE id = $1", company.org_id
      how = {kind: "refunded", allocations: [{creditId: "vc-1", amount: 32_000}, {creditId: "vc-2", amount: 32_000}]}
      match = ->(actor : String) { told(JSON.parse(company.send("/v1/bank-lines/line-40/match", {revision: 1, how: how}, actor: actor).body)) }
      match.call("tom").should contain("only an owner may do this")
      match.call("elena").should eq("done")
    end
  end

  describe "A credit on a bill", tags: "part6" do
    it "covers part of it without posting anything, and can be taken back" do
      company = Company.new
      credit(company)
      bill = open_bill(company)
      entries, owed = company.books["journal"].as_a.size, payable(company)
      use(company, bill["id"].as_s, 4_000)["bill"]["credited"].should eq(4_000)
      {company.books["journal"].as_a.size, payable(company)}.should eq({entries, owed})
      problems(company).should be_empty

      told(use(company, bill["id"].as_s, 6_001)).should eq("Only 60.00 is left of this credit.")
      told(take_back(company)).should eq("done")
      found(company, "bills", bill["id"].as_s)["credited"]?.should be_nil
      found(company, "vendorCredits", "vc-1")["uses"].as_a.should be_empty
      problems(company).should be_empty
    end

    it "is only for bills of its vendor, and never for more than is owed" do
      company = Company.new
      credit(company, amount: 1_000_000)
      bill = open_bill(company)
      told(use(company, open_bill(company, own: false)["id"].as_s, 1)).should eq("This credit is from another vendor.")
      told(use(company, bill["id"].as_s, 0)).should eq("The amount must be above zero.")
      told(use(company, bill["id"].as_s, bill["amount"].as_i + 1)).should contain("is still owed.")
      told(use(company, bill["id"].as_s, bill["amount"].as_i)).should eq("done")
      told(use(company, bill["id"].as_s, 1)).should eq("Only 0.00 is still owed.")
    end

    it "keeps both from being taken back until it is taken off" do
      company = Company.new
      posted = credit(company)
      bill = open_bill(company)
      use(company, bill["id"].as_s, 4_000)
      reverse = ->(entry : JSON::Any) { told(JSON.parse(company.send("/v1/entries/#{entry.as_s}/reverse", {} of String => String).body)) }
      reverse.call(posted["entry"]["id"]).should eq("This credit is used on a bill. Take that back first.")
      reverse.call(bill["entryId"]).should eq("A credit is used on this bill. Take that back first.")
      take_back(company)
      reverse.call(posted["entry"]["id"]).should eq("done")
      told(use(company, bill["id"].as_s, 1)).should eq("This credit was taken back.")
      told(credit(company, "vc-2")).should eq("done")
      problems(company).should be_empty
    end
  end

  # Adds a credit the way the worker does, and lets the agent post it if it may.
  private def self.arrive(company : Company, number : String = "CR-7", amount : Int64 = 10_000_i64, kind : ProposalKind? = ProposalKind::CREDIT) : Proposal
    facts = BillFacts.new(
      vendor: "Brightline Freight", number: number, bill_date: Time.utc(2026, 12, 10), due_date: nil, amount: amount,
      lines: [DocumentLine.new(description: "Late delivery", amount: amount)], bank_last4: "9999", purchase_order: nil, account: nil, summary: "Late delivery", kind: kind,
    )
    Books.change(company.org_id) do |books|
      file = IncomingDocuments::Content.of("%PDF-#{Random::Secure.hex}".to_slice).as(IncomingDocuments::Content)
      document = IncomingDocuments.new(books).add("credit.pdf", file, facts, "tom")
      proposal = Documents::ProposeService.new(books, books.now).call(document, facts)
      Proposals::PostAutomaticallyService.new(books, books.agent(Documents::ProposeService::AGENT).id, books.now).call(proposal.id)
      books.proposal(proposal.id).as(Proposal)
    end
  end

  private def self.resolve(company : Company, proposal : Proposal, what : String = "approve", actor : String = "elena") : JSON::Any
    revision = found(company, "proposals", proposal.id)["revision"]
    JSON.parse(company.send("/v1/proposals/#{proposal.id}/#{what}", {revision: revision}, actor: actor).body)
  end

  describe "A credit that is uploaded", tags: "part6" do
    it "waits for a person, whatever speaks for it, and says nothing about the vendor's bank" do
      company = Company.new
      proposal = arrive(company)
      {proposal.status, proposal.bank_last4, proposal.due_date}.should eq({ProposalStatus::PENDING, "", Time.utc(2026, 12, 10)})
      judged = Books.change(company.org_id) { |books| Assessor.new(books).assess(proposal) }
      {judged.stops, judged.doubts}.should eq({[] of Assessment::Stop, [] of Assessment::Doubt})

      posted = resolve(company, proposal)
      posted["entry"]["lines"].as_a.map { |line| {line["account"], line["debit"], line["credit"]} }.should eq([{"2010", 10_000, 0}, {"5090", 0, 10_000}])
      credit = found(company, "vendorCredits", posted["proposal"]["creditId"].as_s)
      {credit["number"], credit["reason"], credit["proposalId"]}.should eq({"CR-7", "Late delivery", proposal.id})
      found(company, "vendors", "brightline")["bankLast4"].should eq("4402")
      problems(company).should be_empty
    end

    it "takes two people above the limit" do
      company = Company.new
      proposal = arrive(company, amount: 6_500_000_i64)
      resolve(company, proposal, actor: "tom")["kind"].should eq("awaiting_second")
      resolve(company, proposal)["kind"].should eq("posted")
    end

    it "is stopped when it is there already, typed or uploaded" do
      company = Company.new
      credit(company, number: "CR-7")
      told(resolve(company, arrive(company, "cr-7"))).should eq("Credit CR-7 is already in the books.")
      proposal = arrive(company, "CR 7", 20_000_i64)
      Books.change(company.org_id) { |books| Assessor.new(books).assess(proposal).doubts }
        .should eq([Assessment::Doubt::SimilarCredit, Assessment::Doubt::SimilarProposal])
    end

    it "goes back to the queue when it is undone, unless it was used" do
      company = Company.new
      proposal = arrive(company)
      id = resolve(company, proposal)["proposal"]["creditId"].as_s
      bill = open_bill(company)["id"].as_s
      use(company, bill, 1, id)
      told(resolve(company, proposal, "undo")).should eq("This credit is used on a bill. Take that back first.")
      take_back(company, id)
      undone = resolve(company, proposal, "undo")
      {undone["proposal"]["status"], undone["proposal"]["creditId"]?}.should eq({"PENDING", nil})
      resolve(company, proposal)["proposal"]["creditId"].should_not eq(id)
      problems(company).should be_empty
    end
  end

  describe "A credit that is paid out", tags: "part6" do
    match = ->(company : Company, amount : Int32) do
      line = found(company, "bankLines", "line-40")
      JSON.parse(company.send("/v1/bank-lines/line-40/match", {revision: line["revision"], how: {kind: "refunded", allocations: [{creditId: "vc-1", amount: amount}]}}).body)
    end

    it "is settled by the money that came, until that match is undone" do
      company = Company.new
      posted = credit(company, amount: 70_000)
      before = payable(company)
      told(match.call(company, 60_000)).should eq("40.00 is left to match.")
      told(match.call(company, 70_001)).should eq("Only 700.00 is left of credit CR-1.")
      told(match.call(company, 64_000)).should eq("done")
      {payable(company), problems(company)}.should eq({before - 64_000, [] of String})
      told(use(company, open_bill(company)["id"].as_s, 6_001)).should eq("Only 60.00 is left of this credit.")
      told(JSON.parse(company.send("/v1/entries/#{posted["entry"]["id"]}/reverse", {} of String => String).body))
        .should eq("The vendor paid this credit out. Undo that match under Bank first.")

      line = found(company, "bankLines", "line-40")
      company.send("/v1/bank-lines/line-40/unmatch", {revision: line["revision"]}).status_code.should eq(200)
      found(company, "vendorCredits", "vc-1")["refunds"].as_a.should be_empty
      {payable(company), problems(company)}.should eq({before, [] of String})
      told(match.call(company, 64_000)).should eq("done")
    end
  end

  describe "PostgreSQL and a vendor's credit", tags: "part6" do
    it "keeps a credit as it was posted, and never lets it cover too much" do
      company = Company.new
      credit(company)
      bill = open_bill(company)
      use(company, bill["id"].as_s, 4_000)
      org = company.org_id
      refused_by("is posted: reverse it") { sql("UPDATE vendor_credits SET amount_cents = 1 WHERE org_id = $1 AND id = 'vc-1'", org) }
      refused_by("credit_not_overused") { sql("UPDATE vendor_credits SET settled_cents = 10001 WHERE org_id = $1 AND id = 'vc-1'", org) }
      refused_by("used_credit_not_voided") { sql("UPDATE vendor_credits SET voided = TRUE WHERE org_id = $1 AND id = 'vc-1'", org) }
      refused_by("bill_not_overpaid") { sql("UPDATE bills SET credited_cents = amount_cents + 1 WHERE org_id = $1 AND id = $2", org, bill["id"].as_s) }
      refused_by("paid_bill_not_voided") { sql("UPDATE bills SET voided = TRUE WHERE org_id = $1 AND id = $2", org, bill["id"].as_s) }
      refused_by("credit_number_once") do
        sql(<<-SQL, org)
          INSERT INTO vendor_credits (org_id, id, vendor_id, number, on_date, amount_cents, settled_cents, account, reason, voided, entry_id, revision)
          SELECT org_id, 'vc-9', vendor_id, 'cr-1', on_date, amount_cents, 0, account, reason, FALSE, entry_id, 1 FROM vendor_credits WHERE org_id = $1 AND id = 'vc-1'
          SQL
      end
    end

    it "is told on when a bill and its credits disagree" do
      company = Company.new
      credit(company)
      bill = open_bill(company)["id"].as_s
      use(company, bill, 4_000)
      sql "UPDATE vendor_credit_uses SET amount_cents = 3999 WHERE org_id = $1 AND credit_id = 'vc-1'", company.org_id
      problems(company).should eq(["Bill #{bill} does not agree with the credits used on it", "Credit vc-1 does not agree with its uses and refunds"])
    end
  end
end
