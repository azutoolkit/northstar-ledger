require "./concerns/posted"

module Northstar
  # Who released a run.
  class Records::PaymentRelease
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :payment_releases, primary_key: [:org_id, :run_id, :person_id]

    property org_id : Int64
    property run_id : String
    property person_id : String
    property released_at : Time
    property position : Int64?

    include Posted
  end
end
