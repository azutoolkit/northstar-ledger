require "./spec_helper"

# What the walks cannot show: work without a person, and what holds when the code is wrong.
module Northstar::Specs
  private def self.online : Company
    Company.new(Snapshot.from_json(SERVICE_BOOKS))
  end

  SERVICE_BOOKS = JSON.parse(File.read("#{__DIR__}/fixtures/service-walks.json"))["start"].to_json

  private def self.match_automatically(company : Company) : Nil
    BankMatching.perform WorkItem.new(id: 0_i64, org_id: company.org_id, kind: "match", key: "spec", input: JSON.parse(%({"after": 0})), attempts: 0)
  end

  private def self.at_bank(company : Company) : Array(String)
    company.books["payouts"].as_a.select(&.["bankLineId"]?).map(&.["id"].as_s).sort!
  end

  private def self.balance(company : Company, account : String) : Int64
    company.books["balances"][account]?.try(&.as_i64) || 0_i64
  end

  describe "A payout" do
    it "is matched without a person once nothing in it is left to say, with its fees" do
      company = online
      held, fees = balance(company, "1030"), balance(company, "5030")
      match_automatically(company)
      # The others wait for a person: money nobody has explained, or a payout before them.
      at_bank(company).should eq ["po-plain", "wd-1"]
      balance(company, "5030").should eq(fees + 343 + 813 + 426)
      balance(company, "1030").should eq(held - 378_00 - 104_26)
      Books::CheckService.problems(company.org_id).should be_empty

      company.send("/v1/movements/mv-refund/post", {revision: 1, how: {kind: "return"}}).status_code.should eq 200
      company.send("/v1/movements/mv-part/post", {revision: 1, how: {kind: "return"}}).status_code.should eq 200
      company.books["matching"].as_bool.should be_true
      match_automatically(company)
      at_bank(company).should eq ["po-below", "po-plain", "wd-1", "wd-2"]
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "is left to a person when something else has the same amount" do
      company = online
      sql "UPDATE payouts SET amount_cents = 36644, left_cents = left_cents + 10000 - 36644 WHERE org_id = $1 AND id = 'wd-1'", company.org_id
      match_automatically(company)
      at_bank(company).should be_empty
    end

    it "gives back the sales tax that was charged, to the cent" do
      company = online
      tax, returns = balance(company, "2100"), balance(company, "4020")
      company.send("/v1/movements/mv-refund/post", {revision: 1, how: {kind: "return"}}).status_code.should eq 200
      (balance(company, "2100") - tax).should eq 8_00
      (balance(company, "4020") - returns).should eq 100_00
    end

    it "cannot come twice, and neither can what is in it" do
      org = online.org_id
      refused_by("payout_once") { sql "INSERT INTO payouts (org_id, id, service, account_id, outside_id, on_date, amount_cents, left_cents, status) SELECT org_id, 'again', service, account_id, outside_id, on_date, amount_cents, 0, status FROM payouts WHERE org_id = $1 AND id = 'po-plain'", org }
      refused_by("movement_once") { sql "INSERT INTO movements (org_id, id, service, outside_id, kind, on_date, amount_cents, fee_cents, revision) SELECT org_id, 'again', service, outside_id, kind, on_date, amount_cents, 0, 1 FROM movements WHERE org_id = $1 AND id = 'mv-refund'", org }
      refused_by("online_payment_once") { sql "INSERT INTO invoice_payments (org_id, id, invoice_id, on_date, amount_cents, entry_id, service, outside_id) SELECT org_id, 'again', invoice_id, on_date, 1, entry_id, service, outside_id FROM invoice_payments WHERE org_id = $1 AND service = 'square' LIMIT 1", org }
    end

    it "is never at the bank with money nobody has explained, or a fee nobody knows" do
      org = online.org_id
      refused_by("movement_at_bank_is_explained") { sql "UPDATE movements SET bank_line_id = 'bank-po-below' WHERE org_id = $1 AND id = 'mv-refund'", org }
      refused_by("payout_knows_its_fees") { sql "UPDATE invoice_payments SET payout_id = 'po-plain' WHERE org_id = $1 AND service IS NOT NULL AND fee_cents IS NULL", org }
      refused_by("failed_payout_not_at_bank") { sql "UPDATE payouts SET bank_line_id = 'bank-po-plain' WHERE org_id = $1 AND id = 'po-failed'", org }
    end

    it "is found by the check when it does not agree with what is in it" do
      org = online.org_id
      Books::CheckService.problems(org).should be_empty
      sql "UPDATE payouts SET left_cents = left_cents + 1 WHERE org_id = $1 AND id = 'wd-1'", org
      Books::CheckService.problems(org).should eq ["Payout wd-1 does not agree with what is in it", "Payout wd-2 does not agree with what is in it"]
    end
  end
end
