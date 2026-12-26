require "./concerns/of_company"

module Northstar
  # How a person signs in.
  class Records::Login
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :logins, primary_key: [:org_id, :person_id]

    property org_id : Int64
    property person_id : String
    property password_digest : String
    property totp_secret : String?
    property totp_step : Int64

    include OfCompany
  end
end
