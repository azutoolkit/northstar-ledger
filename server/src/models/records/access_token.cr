require "./concerns/expiring"
require "./concerns/found_by_digest"
require "./concerns/of_company"

module Northstar
  # Sessions. Only the digest of a token is here.
  class Records::AccessToken
    include CQL::ActiveRecord::Model(String)
    db_context DATABASE, :access_tokens, primary_key: :digest

    property org_id : Int64
    property person_id : String
    property expires_at : Time

    include OfCompany
    include FoundByDigest
    include Expiring
  end
end
