require "./spec_helper"
require "./support/office"

# A company's own list of accounts: who may change it, where an account may be used, and what never changes.
module Northstar::Specs
  private def self.said(answer : Azu::Testing::Response) : String
    JSON.parse(answer.body).dig?("error", "message").try(&.as_s) || "done"
  end

  private def self.add_account(company : Company, code : String, name : String, purpose : String? = nil, actor : String = "elena") : String
    said(company.send("/v1/accounts", {code: code, name: name, purpose: purpose}.to_h.compact, actor: actor))
  end

  private def self.change_account(company : Company, code : String, name : String, retired : Bool = false) : String
    said(company.send("/v1/accounts/#{code}", {name: name, retired: retired}, method: "PUT"))
  end

  private def self.remove_account(company : Company, code : String) : String
    said(company.send("/v1/accounts/#{code}", {} of String => String, method: "DELETE"))
  end

  private def self.account_row(company : Company, code : String) : JSON::Any?
    company.open_books["accounts"].as_a.find(&.["code"].==(code))
  end

  private def self.charge_credit(company : Company, account : String) : String
    said(company.send("/v1/vendor-credits", {id: "vc-1", vendorId: "brightline", number: "CR-1", on: "2026-12-10", amount: 1000, account: account, reason: "Late"}))
  end

  private def self.bill_for(company : Company, items) : JSON::Any
    customer = company.books["customers"][0]["id"]
    terms = {customerId: customer, issueDate: "2026-12-20", dueDate: "2027-01-20", items: items, taxBps: 0}
    JSON.parse(company.send("/v1/invoices/own-1/finalize", {revision: 0, terms: terms}).body)
  end

  describe "A list of accounts" do
    it "starts with the ones Northstar comes with, in the books of a real company" do
      office = Office.new
      visitor = Visitor.new.tap(&.sign_in(office.email))
      visitor.get("/v1/books")[1]["accounts"].should eq(JSON.parse(Chart::SYSTEM.to_json))
    end

    it "takes an account of the company, and shows it to nobody else" do
      company, other = Company.new, Company.new
      add_account(company, "1530", " Vans ", "LASTING").should eq "done"
      account_row(company, "1530").should eq({"code" => "1530", "name" => "Vans", "purpose" => "LASTING"})
      account_row(other, "1530").should be_nil
      charge_credit(other, "1530").should eq "There is no account 1530."
      charge_credit(company, "1530").should eq "done"
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "is changed by an owner only" do
      company = Company.new
      add_account(company, "5110", "Sampling", actor: "tom").should eq "Only an owner can change the accounts."
      account_row(company, "5110").should be_nil
    end

    it "refuses a purpose nobody knows" do
      add_account(Company.new, "1530", "Vans", "BLUE").should eq "An account can be LASTING or a LOAN."
    end

    it "keeps a retired account in the ledger, and takes nothing new on it" do
      company = Company.new
      add_account(company, "65001", "Sampling costs")
      charge_credit(company, "65001").should eq "done"
      change_account(company, "65001", "Sampling costs", retired: true).should eq "done"
      said(company.send("/v1/vendor-credits", {id: "vc-2", vendorId: "brightline", number: "CR-2", on: "2026-12-10", amount: 1000, account: "65001", reason: "Late"}))
        .should eq "Sampling costs is retired. Choose another account."
      # Taking the credit back still books to it.
      entry = company.books["vendorCredits"].as_a.find!(&.["id"].==("vc-1"))["entryId"]
      said(company.send("/v1/entries/#{entry}/reverse", {} of String => String)).should eq "done"
      remove_account(company, "65001").should eq "These books name Sampling costs already, so it can only be retired."
      change_account(company, "65001", "Sampling costs").should eq "done"
      account_row(company, "65001").should eq({"code" => "65001", "name" => "Sampling costs"})
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "lets go of an account nobody used, and of nothing else" do
      company = Company.new
      add_account(company, "65001", "Sampling costs")
      remove_account(company, "65001").should eq "done"
      account_row(company, "65001").should be_nil
      remove_account(company, "65001").should eq "There is no account 65001."
      remove_account(company, "5010").should eq "Accounts that came with Northstar can be retired, but not removed."
      add_account(company, "65001", "Something else").should eq "done"
    end

    it "keeps a number, a kind and a purpose, whatever a program with a bug does" do
      company = Company.new
      add_account(company, "1530", "Vans", "LASTING")
      ["code = '1531'", "purpose = NULL", "normal_side = 'credit'", "category = 'Expense'"].each do |change|
        refused_by("account_is_fixed") { Northstar::Specs.sql "UPDATE accounts SET #{change} WHERE org_id = $1 AND code = '1530'", company.org_id }
      end
      refused_by("number_says_the_kind") do
        Northstar::Specs.sql "INSERT INTO accounts (org_id, code, name, category, normal_side) VALUES ($1, '6100', 'Odd', 'Asset', 'debit')", company.org_id
      end
      refused_by("account_name_once") do
        Northstar::Specs.sql "INSERT INTO accounts (org_id, code, name, category, normal_side) VALUES ($1, '6100', 'Vans', 'Expense', 'debit')", company.org_id
      end
      add_account(company, "6100", "VANS").should eq "1530 is called Vans already."
    end

    it "takes one of two that ask for the same number at once" do
      company = Company.new
      answers = Channel(String).new
      2.times { |index| spawn { answers.send(add_account(company, "65001", "Kind #{index}")) } }
      told = [answers.receive, answers.receive]
      told.count("done").should eq 1
      told.count(&.starts_with?("65001 is Kind")).should eq 1
    end
  end

  describe "An invoice for several kinds of sales" do
    it "posts a line for each account, and one that says nothing goes to Sales Revenue" do
      company = Company.new
      add_account(company, "4030", "Repairs")
      posted = bill_for(company, [
        {description: "Beans", quantity: 2, unitPrice: 500, account: "4010"},
        {description: "Grinder repair", quantity: 1, unitPrice: 7000, account: "4030"},
        {description: "More beans", quantity: 1, unitPrice: 300},
      ].map(&.to_h))
      posted["entry"]["lines"].as_a.map { |line| {line["account"], line["debit"], line["credit"]} }.should eq([{"1020", 8300, 0}, {"4010", 0, 1300}, {"4030", 0, 7000}])
      posted["invoice"]["items"].as_a.map(&.["account"]?).should eq([nil, "4030", nil])
      remove_account(company, "4030").should eq "These books name Repairs already, so it can only be retired."
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "is refused on an account that earns nothing" do
      company = Company.new
      {"4020" => "An invoice cannot be for Sales Returns.", "5010" => "An invoice cannot be for Software.", "4999" => "There is no account 4999."}.each do |account, problem|
        bill_for(company, [{description: "Beans", quantity: 1, unitPrice: 500, account: account}]).dig("error", "message").should eq problem
      end
    end
  end

  describe "A retired account" do
    it "is what keeps the next bill of its vendor from posting by itself" do
      company = Company.new
      # Another bill of theirs waits with it, so this is past the rules.
      Northstar::Specs.sql "UPDATE accounts SET retired = true WHERE org_id = $1 AND code = '5090'", company.org_id
      said(company.send("/v1/policy", {minConfidence: 50}, method: "PUT")).should eq "done"
      bill = BillFacts.new(
        vendor: "Brightline Freight", number: "BF-91900", bill_date: Time.utc(2026, 12, 23), due_date: nil, amount: 65_000_i64,
        lines: [DocumentLine.new(description: "Deliveries", amount: 65_000_i64)], bank_last4: "4402", purchase_order: nil, account: nil, summary: "Deliveries",
      )
      Books.change(company.org_id) do |books|
        document = IncomingDocuments.new(books).add("bill.pdf", IncomingDocuments::Content.of("%PDF-retired".to_slice).as(IncomingDocuments::Content), bill, "tom")
        proposal = Documents::ProposeService.new(books, books.now).call(document, bill)
        Proposals::PostAutomaticallyService.new(books, books.agent(Documents::ProposeService::AGENT).id, books.now).call(proposal.id)
        waiting = books.proposal(proposal.id).as(Proposal)
        assessed = Assessor.new(books).assess(waiting)
        # Nothing else would have kept it.
        {assessed.confidence >= 50, assessed.stops.empty?, assessed.second_person}.should eq({true, true, nil})
        {waiting.status, waiting.account, assessed.doubts}.should eq({ProposalStatus::PENDING, "5050", [Assessment::Doubt::RetiredAccount]})
      end
    end

    it "stays retired when somebody who has not seen that renames it" do
      company = Company.new
      change_account(company, "5010", "Software", retired: true).should eq "done"
      said(company.send("/v1/accounts/5010", {name: "Tools"}, method: "PUT")).should eq "done"
      account_row(company, "5010").should eq({"code" => "5010", "name" => "Tools", "retired" => true})
    end

    it "still has a place for earlier profit in an export" do
      company = Company.new
      change_account(company, "3020", "Retained Earnings", retired: true).should eq "done"
      Books.view(company.org_id, &.exported_accounts).map(&.code).should contain("3020")
    end
  end

  describe "Suggesting a counterpart" do
    it "reads names in every script, and does not take one for another" do
      there = ->(name : String) { OutsideAccount.new(id: "1", name: name, category: "Expense") }
      ours = Account.new(code: "65001", name: "Обучение")
      Exports::Suggestions.for(ours, [there.call("Реклама (Northstar)")]).should be_nil
      Exports::Suggestions.for(ours, [there.call("Реклама")]).should be_nil
      Exports::Suggestions.for(ours, [there.call("обучение")]).should_not be_nil
      Exports::Suggestions.for(Account.new(code: "65002", name: "Travel: Europe"), [there.call("Travel: Europe")]).should_not be_nil
    end
  end

  describe "The invoice a customer opens" do
    it "says nothing about accounts" do
      company = Company.new
      add_account(company, "4030", "Repairs")
      bill_for(company, [{description: "Grinder repair", quantity: 1, unitPrice: 7000, account: "4030"}])
      paper = Books.view(company.org_id) { |books| Paper.of(books, books.invoice("own-1").as(Invoice)) }
      JSON.parse(paper.to_json)["items"].should eq(JSON.parse(%([{"description":"Grinder repair","quantity":1,"unitPrice":7000}])))
    end
  end

  describe "Reading a bill" do
    it "offers the accounts of the company, and none that is retired" do
      company = Company.new
      add_account(company, "65001", "Sampling costs")
      change_account(company, "5070", "Marketing", retired: true).should eq "done"
      accounts = Books.view(company.org_id, &.chart).billable
      Documents::BillReader.current.as(Documents::BillReader).read(IncomingDocuments::Content.of(FakeClaude.pdf(FakeClaude.answer)).as(IncomingDocuments::Content), accounts)
      sent = CLAUDE.requests.last["output_config"].to_json
      {sent.includes?("65001 Sampling costs"), sent.includes?("5070")}.should eq({true, false})
    end
  end
end
