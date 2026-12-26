require "./concerns/of_company"

module Northstar
  # The one link a person can choose a password with.
  class Records::Link
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :links, primary_key: [:org_id, :person_id]

    property org_id : Int64
    property person_id : String
    property kind : String
    property digest : String
    property expires_at : Time

    include OfCompany
  end
end
