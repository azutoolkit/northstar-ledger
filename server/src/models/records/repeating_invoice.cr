require "./concerns/of_company"

module Northstar
  # Invoices that come back.
  class Records::RepeatingInvoice
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :repeating_invoices, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property customer_id : String
    property items : JSON::Any
    property tax_bps : Int32
    property every : String
    property first_day : Time
    property last_day : Time?
    property? sends : Bool
    property sends_to : String?
    property next_on : Time?
    property billed_on : Time?
    property? paused : Bool
    property? stopped : Bool
    property prepared_by : String
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
