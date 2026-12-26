require "./concerns/of_company"

module Northstar
  # Pages where a customer pays.
  class Records::Checkout
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :checkouts, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property invoice_id : String?
    property request_id : String?
    property service : String
    property amount_cents : Int64
    property status : String
    property outside_id : String?
    property link_id : String?
    property address : String?
    property started_at : Time
    property position : Int64?

    include OfCompany
  end
end
