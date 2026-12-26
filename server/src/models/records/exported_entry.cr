require "./concerns/of_company"

module Northstar
  # What became of an entry there.
  class Records::ExportedEntry
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :exported_entries, primary_key: [:org_id, :export_id, :entry_id]

    property org_id : Int64
    property export_id : String
    property entry_id : String
    property status : String
    property accounts : JSON::Any
    property outside_id : String?
    property reason : String?
    property asked_at : Time?
    property attempts : Int32
    property round : Int32

    include OfCompany
  end
end
