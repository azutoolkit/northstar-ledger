require "./concerns/found_by_digest"
require "./concerns/of_company"

module Northstar
  # A link that shows a customer an invoice or a request. Found by its digest, before anybody knows whose it is.
  class Records::CustomerLink
    include CQL::ActiveRecord::Model(String)
    db_context DATABASE, :customer_links, primary_key: :digest

    property org_id : Int64
    property invoice_id : String?
    property request_id : String?
    property sealed_token : String

    include OfCompany
    include FoundByDigest
  end
end
