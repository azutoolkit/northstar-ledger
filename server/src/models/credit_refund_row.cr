module Northstar
  value CreditRefundRow, id : String, credit_id : String, on : Day, amount : Cents, line_id : String, entry_id : String do
    def refund : CreditRefund
      CreditRefund.new(id: id, on: on, amount: amount, line_id: line_id, entry_id: entry_id)
    end
  end
end
