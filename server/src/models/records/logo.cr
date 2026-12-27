require "./concerns/of_company"

module Northstar
  # The picture on a company's invoices.
  class Records::Logo
    include CQL::ActiveRecord::Model(Int64)
    db_context DATABASE, :logos, primary_key: :org_id

    property content : Bytes

    include OfCompany
  end
end
