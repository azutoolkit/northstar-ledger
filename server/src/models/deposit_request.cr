module Northstar
  # Asks a customer to pay ahead. It is no invoice: nobody owes anything, and nothing is posted before it is paid.
  # `deposit_id` is the deposit that paid it.
  value DepositRequest, id : String, number : Int32, customer_id : String, on : Day, due_date : Day, amount : Cents, description : String,
    prepared_by : String, withdrawn : Bool, deposit_id : String? = nil, revision : Int32 do
    def open? : Bool
      !withdrawn && deposit_id.nil?
    end

    # What is still to be paid: all of it, or nothing.
    def due : Cents
      open? ? amount : 0_i64
    end

    def called : String
      number.to_s
    end
  end
end
