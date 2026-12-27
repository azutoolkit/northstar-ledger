require "./concerns/posted"

module Northstar
  # Every command that changed the books, and what it answered.
  class Records::Command
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :commands, primary_key: [:org_id, :key]

    property org_id : Int64
    property key : String
    property actor_id : String
    property command : JSON::Any
    property outcome : JSON::Any
    property done_at : Time
    property position : Int64?

    include Posted
  end
end
