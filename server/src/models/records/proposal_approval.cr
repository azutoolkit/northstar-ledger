require "./concerns/of_company"

module Northstar
  # Who approved a proposal that needs two.
  class Records::ProposalApproval
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :proposal_approvals, primary_key: [:org_id, :proposal_id, :person_id]

    property org_id : Int64
    property proposal_id : String
    property person_id : String
    property approved_at : Time
    property position : Int64?

    include OfCompany
  end
end
