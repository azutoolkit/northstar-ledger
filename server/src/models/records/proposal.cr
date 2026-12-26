require "./concerns/of_company"

module Northstar
  # Bills and credits as they were read, waiting for a decision or decided.
  class Records::Proposal
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :proposals, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property kind : String?
    property credit_id : String?
    property typed : Bool?
    property vendor_id : String
    property bill_number : String
    property bill_date : Time
    property amount_cents : Int64
    property account : String
    property split : JSON::Any?
    property posting_date : Time
    property due_date : Time
    property summary : String
    property rationale : String
    property received_at : Time
    property document : JSON::Any
    property bank_last4 : String
    property purchase_order : JSON::Any?
    property status : String
    property bank_verified_by : String?
    property rejection : JSON::Any?
    property decided_at : Time?
    property bill_id : String?
    property revision : Int32
    property added_by : String?
    property position : Int64?

    include OfCompany
  end
end
