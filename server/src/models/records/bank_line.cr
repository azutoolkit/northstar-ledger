require "./concerns/of_company"

module Northstar
  # What the bank says happened.
  class Records::BankLine
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :bank_lines, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property on_date : Time
    property amount_cents : Int64
    property description : String
    property match : JSON::Any?
    property takes_back : String?
    property revision : Int32
    property position : Int64?

    include OfCompany
  end
end
