require "./concerns/of_company"

module Northstar
  # A company. Its row is the lock its commands wait for.
  class Records::Organization
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :organizations

    property name : String
    property auto_limit_cents : Int64
    property min_confidence : Int32
    property dual_approval_above_cents : Int64
    property sales_tax_bps : Int32
    property bank_opening_cents : Int64
    property bank_balance_cents : Int64
    property invoices_before : Int32
    property fixed_now : Time?
    property? auto_post : Bool
    property? auto_match : Bool
    property? send_reminders : Bool
    property color : String
    property address : String?
    property instructions : String?
    property logo : String?
  end
end
