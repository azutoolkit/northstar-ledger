require "./concerns/of_company"

module Northstar
  # The company's accounts at services outside. The keys are sealed.
  class Records::Connection
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :connections, primary_key: [:org_id, :service]

    property org_id : Int64
    property service : String
    property account_id : String
    property account_name : String
    property place_id : String?
    property places : JSON::Any
    property sealed_keys : String?
    property status : String
    property problem : String?
    property connected_by : String
    property connected_at : Time
    property began_at : Time
    property renew_at : Time?
    property worked_at : Time?
    property synced_until : Time?
    property reads_from : Time?
    property cursor : String?
    property balance_cents : Int64?
    property revision : Int32
    property renewing_until : Time?

    include OfCompany

    # Whether any company here still uses an account at a service.
    def self.anywhere?(service : String, account_id : String) : Bool
      query.where(service: service, account_id: account_id).where("status <> 'DISCONNECTED'").exists?
    end
  end
end
