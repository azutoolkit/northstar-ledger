require "./concerns/of_company"

module Northstar
  # What Plaid holds for the company.
  class Records::PlaidMoney
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :plaid_money, primary_key: :org_id

    property last_event : Int64
    property explained_cents : Int64
    property available_cents : Int64
    property arriving_cents : Int64
    property checked_at : Time
    property difference_cents : Int64
    property differs_since : Time?
    property held_by : String?
    property held_until : Time?

    include OfCompany
  end
end
