require "./concerns/of_company"

module Northstar
  # Codes that work once when the second step is lost.
  class Records::RecoveryCode
    include CQL::ActiveRecord::Model({Int64, String, String})
    db_context DATABASE, :recovery_codes, primary_key: [:org_id, :person_id, :digest]

    property org_id : Int64
    property person_id : String
    property digest : String

    include OfCompany
  end
end
