require "./spec_helper"

module Northstar::Specs
  # A pending bill one person may approve, with nothing in its way.
  private def self.simple_proposal(books : JSON::Any) : JSON::Any
    books["proposals"].as_a.find! { |proposal| proposal["id"] == "p-meridian" }
  end

  private def self.approve(company : Company, **options)
    proposal = simple_proposal(company.books)
    company.send("/v1/proposals/#{proposal["id"]}/approve", {revision: proposal["revision"]}, **options)
  end

  describe "A command" do
    it "is done once, however often it arrives" do
      company = Company.new
      proposal = simple_proposal(company.books)
      path = "/v1/proposals/#{proposal["id"]}/approve"
      before = company.books["journal"].size
      bodies = Array.new(3) { company.send(path, {revision: proposal["revision"]}, key: "the-same-key").body }
      bodies.uniq.size.should eq 1
      JSON.parse(bodies.first)["kind"].should eq "posted"
      company.books["journal"].size.should eq before + 1
    end

    it "is done once when the copies arrive together" do
      company = Company.new
      proposal = simple_proposal(company.books)
      before = company.books["journal"].size
      answers = Channel(String).new
      10.times do
        spawn { answers.send company.send("/v1/proposals/#{proposal["id"]}/approve", {revision: proposal["revision"]}, key: "the-same-key").body }
      end
      Array.new(10) { answers.receive }.uniq.size.should eq 1
      company.books["journal"].size.should eq before + 1
    end

    it "loses to an earlier one on the same thing, and different ones get numbers without gaps" do
      company = Company.new
      proposal = simple_proposal(company.books)
      statuses = Channel(Int32).new
      10.times do |index|
        spawn { statuses.send company.send("/v1/proposals/#{proposal["id"]}/approve", {revision: proposal["revision"]}, key: "different-#{index}").status_code }
        spawn { statuses.send company.send("/v1/invoices/new-#{index}/finalize", {revision: 0, terms: TERMS}, key: "invoice-#{index}").status_code }
      end
      Array.new(20) { statuses.receive }.tally.should eq({200 => 11, 409 => 9})
      Books::CheckService.problems(company.org_id).should be_empty
      books = company.books
      books["journal"].as_a.map(&.["number"].as_i).should eq((1..books["journal"].size).to_a)
      numbers = books["invoices"].as_a.compact_map(&.["number"].as_i?).sort!
      numbers.last(10).each_cons(2) { |(one, next_one)| next_one.should eq one + 1 }
    end

    it "does not share its key with another request or another person" do
      company = Company.new
      approve(company, key: "the-same-key").status_code.should eq 200
      other = company.send("/v1/entries/je-1/reverse", {} of String => String, key: "the-same-key")
      {other.status_code, JSON.parse(other.body)["error"]["code"]}.should eq({409, "key_reused"})
    end

    it "leaves nothing behind when it is refused, so its key can be used again" do
      company = Company.new
      before = company.books
      company.send("/v1/invoices/new/finalize", {revision: 0, terms: TERMS.merge({dueDate: "2026-01-01"})}, key: "the-same-key").status_code.should eq 422
      company.books.should eq before
      company.send("/v1/invoices/new/finalize", {revision: 0, terms: TERMS}, key: "the-same-key").status_code.should eq 200
    end

    it "needs a key" do
      company = Company.new
      response = company.send("/v1/entries/je-1/reverse", {} of String => String, key: "short")
      {response.status_code, JSON.parse(response.body)["error"]["code"]}.should eq({400, "idempotency_key_required"})
      # Those of automatic work: whoever took one would stop it.
      company.send("/v1/customers", {id: "c-1", name: "Inn", termsDays: 14}, key: "auto-line-1-r1").status_code.should eq(400)
    end

    it "is kept with who sent it" do
      company = Company.new
      approve(company, actor: "tom", key: "from-tom")
      receipt = DATABASE.query.from(:commands).where(org_id: company.org_id, key: "from-tom").first!(as: Receipt)
      receipt.actor_id.should eq "tom"
      receipt.command["do"].as_s.should start_with("POST /v1/proposals/")
    end
  end

  describe "What a request may say" do
    it "refuses input that is not whole, not a date or far too large" do
      company = Company.new
      before = company.books
      invoice = before["invoices"].as_a.find! { |each| each["state"] == "ISSUED" }
      path = "/v1/invoices/#{invoice["id"]}/payments"
      [
        {revision: 1, amount: 10.5, on: "2026-12-24"}, {revision: 1, amount: "ten", on: "2026-12-24"},
        {revision: 1, amount: 1, on: "2026-13-45"}, {revision: 1, on: "2026-12-24"},
        {revision: 1, amount: 9_007_199_254_740_992_i64, on: "2026-12-24"},
      ].each { |body| company.send(path, body).status_code.should be_close(411, 11) }
      company.books.should eq before
    end

    it "refuses an account that does not exist, or that bills may not touch" do
      company = Company.new
      proposal = simple_proposal(company.books)
      {"9999", "2010", "1010"}.each do |account|
        terms = {amount: 100, account: account, postingDate: "2026-12-20", dueDate: "2026-12-30"}
        response = company.send("/v1/proposals/#{proposal["id"]}/approve", {revision: proposal["revision"], terms: terms})
        {response.status_code, JSON.parse(response.body)["error"]["code"]}.should eq({422, "invalid_input"})
      end
    end
  end

  TERMS = {
    customerId: "juniper", issueDate: "2026-12-24", dueDate: "2027-01-23", taxBps: 0,
    items: [{description: "Whole bean", quantity: 2, unitPrice: 1_850}],
  }
end
