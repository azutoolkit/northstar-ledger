require "./concerns/of_company"

module Northstar
  # Keys that cost money until the service confirms their end. Sealed.
  class Records::AccessEnding
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :accesses_ending, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property service : String
    property sealed_keys : String

    include OfCompany
  end
end
