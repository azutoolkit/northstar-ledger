require "./concerns/of_company"

module Northstar
  # One payment of a run at Plaid.
  class Records::PlaidTransfer
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :plaid_transfers, primary_key: [:org_id, :run_id, :bill_id]

    property org_id : Int64
    property run_id : String
    property bill_id : String
    property key : String
    property asked_at : Time?
    property authorization_id : String?
    property authorized_at : Time?
    property transfer_id : String?

    include OfCompany
  end
end
