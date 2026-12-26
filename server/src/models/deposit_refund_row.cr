module Northstar
  value DepositRefundRow, id : String, deposit_id : String, on : Day, amount : Cents, line_id : String? = nil, movement_id : String? = nil, entry_id : String do
    def refund : DepositRefund
      DepositRefund.new(id: id, on: on, amount: amount, line_id: line_id, movement_id: movement_id, entry_id: entry_id)
    end
  end
end
