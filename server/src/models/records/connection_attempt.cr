require "./concerns/expiring"
require "./concerns/found_by_digest"
require "./concerns/of_company"

module Northstar
  # Somebody on the way to a service and back. Found by the digest of what comes back with them.
  class Records::ConnectionAttempt
    include CQL::ActiveRecord::Model(String)
    db_context DATABASE, :connection_attempts, primary_key: :digest

    property org_id : Int64
    property person_id : String
    property service : String
    property expires_at : Time
    property visit : String?

    include OfCompany
    include FoundByDigest
    include Expiring
  end
end
