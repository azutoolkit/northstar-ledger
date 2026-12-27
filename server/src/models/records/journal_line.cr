require "./concerns/posted"

module Northstar
  # The sides of what was posted.
  class Records::JournalLine
    include CQL::ActiveRecord::Model({Int64, String, Int32})
    db_context DATABASE, :journal_lines, primary_key: [:org_id, :entry_id, :line]

    property org_id : Int64
    property entry_id : String
    property line : Int32
    property account : String
    property debit_cents : Int64
    property credit_cents : Int64
    property posting_date : Time?
    property entry_number : Int64?

    include Posted
  end
end
