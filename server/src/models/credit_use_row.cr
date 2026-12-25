module Northstar
  value CreditUseRow, id : String, credit_id : String, on : Day, bill_id : String, amount : Cents do
    def use : CreditUse
      CreditUse.new(id: id, on: on, bill_id: bill_id, amount: amount)
    end
  end
end
