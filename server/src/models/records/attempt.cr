require "./concerns/of_company"

module Northstar
  # How often something was tried from one place. Belongs to no company, because nobody has signed in yet.
  class Records::Attempt
    include CQL::ActiveRecord::Model(String)
    db_context DATABASE, :attempts, primary_key: :key

    property count : Int32
    property resets_at : Time
  end
end
