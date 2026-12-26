require "./concerns/of_company"

module Northstar
  # Work written down with what caused it.
  class Records::OutboxJob
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :job_outbox

    property org_id : Int64
    property kind : String
    property key : String
    property input : JSON::Any
    property attempts : Int32?
    property added_at : Time?
    property hand_over_at : Time?
    property done_at : Time?

    include OfCompany

    # Redis carries only the number.
    def self.numbered(id : Int64) : OutboxJob?
      find(id)
    end

    # What is not done, of every company: the worker serves them all.
    def self.open
      query.where(done_at: nil)
    end
  end
end
