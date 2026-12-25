module Northstar
  # Bills that are paid together. `pay_on` is the day a file asks the bank to pay on, and `trouble` why Plaid does not send what is still open.
  value PaymentRun, id : String, number : Int32, way : PaymentWay, status : PaymentRunStatus, prepared_by : String, prepared_at : Time,
    releases : Array(Decision) = [] of Northstar::Decision, released_at : Time?, pay_on : Day?, sent_on : Day?,
    items : Array(PaymentItem) = [] of Northstar::PaymentItem, trouble : String? = nil, revision : Int32 do
    def total : Cents
      items.sum(0_i64, &.amount)
    end
  end
end
