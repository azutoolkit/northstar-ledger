require "./concerns/of_company"

module Northstar
  # Contracts and orders invoices are made from.
  class Records::SalesDocument
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :sales_documents, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property name : String
    property media_type : String
    property content : Bytes
    property digest : String
    property status : String
    property problem : String?
    property facts : JSON::Any?
    property tries : Int32?
    property added_by : String
    property added_at : Time
    property position : Int64?

    include OfCompany
  end
end
