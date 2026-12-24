require "./spec_helper"

module Northstar::Specs
  private DECEMBER = "/v1/periods/2026-12-01/lock"
  private NOTHING  = {} of String => String

  private def self.january(company : Company) : Company
    Specs.sql("UPDATE organizations SET fixed_now = '2027-01-04T09:00:00Z' WHERE id = $1", company.org_id)
    company
  end

  private def self.code(response : Azu::Testing::Response) : {Int32, String}
    {response.status_code, JSON.parse(response.body)["error"]["code"].as_s}
  end

  # The refusals that depend on the month alone are in the walks.
  describe Periods::LockService do
    it "locks a month that is over, once, and PostgreSQL then refuses entries in it" do
      company = january(Company.new)
      Books.change(company.org_id, &.open_months_ahead)
      code(company.send(DECEMBER, NOTHING, actor: "tom")).should eq({403, "not_allowed"})
      code(company.send("/v1/periods/2027-01-01/lock", NOTHING)).should eq({422, "wrong_state"})
      locked = company.send(DECEMBER, NOTHING)
      locked.status_code.should eq(200)
      JSON.parse(locked.body)["period"].should eq(JSON.parse(%({"start": "2026-12-01", "end": "2026-12-31", "status": "LOCKED"})))
      code(company.send(DECEMBER, NOTHING)).should eq({409, "already_decided"})
      code(company.send("/v1/proposals/p-northline/approve", {revision: 1})).should eq({422, "period_closed"})
      company.send("/v1/periods/2027-01-01/lock", NOTHING).status_code.should eq(422)
    end

    it "is refused while the ledger and the documents disagree" do
      company = january(Company.new)
      Specs.sql("UPDATE bills SET paid_cents = paid_cents + 1 WHERE org_id = $1 AND NOT voided AND paid_cents = 0", company.org_id)
      code(company.send(DECEMBER, NOTHING)).should eq({409, "books_disagree"})
    end
  end
end
