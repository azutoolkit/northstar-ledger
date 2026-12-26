module Northstar
  value DepositUseRow, id : String, deposit_id : String, on : Day, invoice_id : String, amount : Cents, entry_id : String do
    def use : DepositUse
      DepositUse.new(id: id, on: on, invoice_id: invoice_id, amount: amount, entry_id: entry_id)
    end
  end
end
