require "./concerns/of_company"

module Northstar
  # Bills paid by card, until the bank takes the sum.
  class Records::CardBatch
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :card_batches, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property on_date : Time
    property amount_cents : Int64
    property fee_cents : Int64
    property entry_id : String
    property bank_line_id : String?
    property position : Int64?

    include OfCompany
  end
end
