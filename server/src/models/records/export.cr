require "./concerns/of_company"

module Northstar
  # Sending the journal to accounting software.
  class Records::Export
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :exports, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property service : String
    property company_id : String
    property company_name : String
    property choices : JSON::Any
    property read_at : Time
    property first_day : Time?
    property? opening : Bool
    property started_by : String?
    property started_at : Time?
    property held_by : String?
    property held_until : Time?
    property revision : Int32

    include OfCompany
  end
end
