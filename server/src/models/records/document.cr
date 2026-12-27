require "./concerns/of_company"

module Northstar
  # Files with bills, as they came in.
  class Records::Document
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :documents, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property name : String
    property media_type : String
    property content : Bytes
    property digest : String
    property status : String
    property problem : String?
    property bill : JSON::Any?
    property run_id : String?
    property proposal_id : String?
    property added_by : String
    property added_at : Time
    property position : Int64?

    include OfCompany
  end
end
