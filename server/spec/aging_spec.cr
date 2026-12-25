require "./spec_helper"
require "./support/office"

# Who owed what on a day has to come to what the accounts held on that day, whatever happened since.
module Northstar::Specs
  private def self.aging(company : Company, side : String, on : String) : JSON::Any
    JSON.parse(company.get("/v1/aging?side=#{side}&on=#{on}").body)
  end

  private def self.left(aging : JSON::Any, id : String) : Int64
    aging["documents"].as_a.find(&.["id"].==(id)).try(&.["left"].as_i64) || 0_i64
  end

  private def self.agree(company : Company, on : String) : Nil
    %w[receivables payables].each do |side|
      found = aging(company, side, on)
      {on, side, found["documents"].as_a.sum(0_i64, &.["left"].as_i64)}.should eq({on, side, found["balance"]})
    end
  end

  # A match that is taken back today leaves the days in between as they were.
  private def self.rematch(company : Company, id : String, how) : {String, String, JSON::Any, JSON::Any}
    line = company.books["bankLines"].as_a.find!(&.["id"].==(id))
    matched = JSON.parse(company.send("/v1/bank-lines/#{id}/match", {revision: line["revision"], how: how}).body)
    day = matched["entries"][0]["postingDate"].as_s
    before = aging(company, "payables", day)
    company.send("/v1/bank-lines/#{id}/unmatch", {revision: matched["line"]["revision"]}).status_code.should eq(200)
    {day, matched["entries"][0]["id"].as_s, before, aging(company, "payables", day)}
  end

  describe "Aging" do
    it "comes to what the accounts held, on every day" do
      [Company.new, Company.new(Snapshot.from_json(JSON.parse(File.read("#{__DIR__}/fixtures/payment-walks.json"))["start"].to_json))].each do |company|
        first = Time.utc(2026, 9, 28)
        (0..13).each { |week| agree(company, Dates::WIRE.format(first + (week * 7).days)) }
        agree(company, "2026-12-24")
      end
    end

    it "knows what a vendor paid out and what was undone since" do
      company = Company.new
      company.send("/v1/vendor-credits", {id: "vc-1", vendorId: "brightline", number: "CR-1", on: "2026-12-10", amount: 64_000, account: "5030", reason: "Late"}).status_code.should eq(200)
      day, _, before, after = rematch(company, "line-40", {kind: "refunded", allocations: [{creditId: "vc-1", amount: 64_000}]})
      {left(before, "vc-1"), left(after, "vc-1")}.should eq({0, 0})
      agree(company, day)
      left(aging(company, "payables", "2026-12-24"), "vc-1").should eq(-64_000)
      left(aging(company, "payables", "2026-12-09"), "vc-1").should eq(0)
    end

    it "owes a bill again while its payment is back, and not once that was a mistake" do
      start = JSON.parse(File.read("#{__DIR__}/fixtures/payment-walks.json"))["start"].to_json
      company = Company.new(Snapshot.from_json(start))
      paid = left(aging(company, "payables", "2026-12-24"), "bill-CG-3527")
      # The bill waits in a payment, and that has to go before the return can.
      waiting = company.books["paymentRuns"].as_a.find!(&.["number"].==(8))
      company.send("/v1/payment-runs/#{waiting["id"].as_s}/cancel", {revision: waiting["revision"]}).status_code.should eq(200)
      day, _, before, after = rematch(company, "bank-back", {kind: "returned", paymentId: "paid-run-earlier-bill-CG-3527"})
      {day, left(before, "bill-CG-3527"), left(after, "bill-CG-3527")}.should eq({"2026-12-24", paid + 10_100, paid})
      agree(company, day)
    end

    it "shows a credit where it was used, as long as it was" do
      company = Company.new
      bill = company.books["bills"].as_a.find! { |one| one["vendorId"] == "tidewater" && one["paid"] == 0 && !one["voided"].as_bool }["id"].as_s
      whole = left(aging(company, "payables", "2026-12-20"), bill)
      used = JSON.parse(company.send("/v1/vendor-credits/vc-tidewater/uses", {revision: 1, billId: bill, amount: 6_500}).body)
      sql "UPDATE vendor_credit_uses SET on_date = '2026-12-18' WHERE org_id = $1", company.org_id
      company.send("/v1/vendor-credits/vc-tidewater/uses/#{used["credit"]["uses"][0]["id"]}/take-back", {revision: 2}).status_code.should eq(200)
      %w[2026-12-17 2026-12-20 2026-12-24].map { |day| left(aging(company, "payables", day), bill) }.should eq([whole, whole - 6_500, whole])
      agree(company, "2026-12-20")
    end

    it "keeps opening balances with their invoices and bills, until they are taken back" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      start = Time.utc.at_beginning_of_month
      on, due = Dates::WIRE.format(start), Dates::WIRE.format(start - 40.days)
      dated = Dates::WIRE.format(start - 70.days)
      opening = {
        start: on, bank: 0, nextInvoice: 1001, balances: [{account: "3010", amount: -50_000}],
        invoices: [{customer: "Harbor Inn", number: "A-1", issueDate: dated, dueDate: due, due: 30_000}],
        bills: [{vendor: "Pine Supply", number: "77", billDate: dated, dueDate: due, due: 80_000}],
      }
      visitor.command("/v1/opening", {opening: opening})[0].should eq(200)
      read = ->(side : String) { visitor.get("/v1/aging?side=#{side}&on=#{on}")[1] }
      {read.call("receivables")["documents"][0]["number"], read.call("receivables")["balance"]}.should eq({"A-1", 30_000})
      {read.call("payables")["documents"][0]["left"], read.call("payables")["balance"]}.should eq({80_000, 80_000})
      visitor.command("/v1/opening/take-back")[0].should eq(200)
      %w[receivables payables].each { |side| {read.call(side)["documents"].as_a.size, read.call(side)["balance"]}.should eq({0, 0}) }
    end

    it "needs a side and a day that exist" do
      company = Company.new
      ["", "side=receivables", "side=both&on=2026-12-01", "side=payables&on=2026-02-30", "side=payables&on=x"].each do |query|
        {query, company.get("/v1/aging?#{query}").status_code}.should eq({query, 422})
      end
    end
  end
end
