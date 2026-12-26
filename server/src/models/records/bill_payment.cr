require "./concerns/of_company"

module Northstar
  # What was paid of a bill.
  class Records::BillPayment
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :bill_payments, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property bill_id : String
    property on_date : Time
    property amount_cents : Int64
    property entry_id : String
    property bank_line_id : String?
    property reversal_id : String?
    property via : String?
    property returned_on : Time?
    property returned_line_id : String?
    property by_card : Bool?
    property position : Int64?

    include OfCompany
  end
end
