require "./concerns/of_company"

module Northstar
  # How often something was tried from one place. Belongs to no company, because nobody has signed in yet.
  class Records::Attempt
    include CQL::ActiveRecord::Model(String)
    db_context DATABASE, :attempts, primary_key: :key

    property count : Int32
    property resets_at : Time

    def self.forget(key : String) : Nil
      schema.delete.from(table).where(key: key).commit
    end

    def self.remove_past(now : Time) : Nil
      schema.delete.from(table).where("resets_at <= ?", now).commit
    end
  end
end
