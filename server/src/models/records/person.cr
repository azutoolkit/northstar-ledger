require "./concerns/of_company"

module Northstar
  # People, and agents that work for them.
  class Records::Person
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :people, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property name : String
    property role : String
    property kind : String
    property access : String?
    property email : String?
    property left_at : Time?
    property joined_at : Time?
    property position : Int64?

    include OfCompany
  end
end
