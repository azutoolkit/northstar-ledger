require "./concerns/of_company"

module Northstar
  # What a customer owes.
  class Records::Invoice
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :invoices, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property number : Int32?
    property reference : String?
    property state : String
    property customer_id : String
    property issue_date : Time
    property due_date : Time
    property items : JSON::Any
    property tax_bps : Int32
    property prepared_by : String
    property note : String?
    property entry_id : String?
    property total_cents : Int64
    property paid_cents : Int64
    property credited_cents : Int64
    property deposited_cents : Int64?
    property repeating_id : String?
    property repeated_on : Time?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
