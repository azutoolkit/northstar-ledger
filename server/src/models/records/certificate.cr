require "./concerns/of_company"

module Northstar
  # The certificate a bank asks for. The key is sealed.
  class Records::Certificate
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :certificates, primary_key: :org_id

    property sealed_key : String
    property certificate : String
    property ends_at : Time

    include OfCompany
  end
end
