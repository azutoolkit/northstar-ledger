module Northstar
  # Part of a deposit that pays part of an invoice.
  value DepositUse, id : String, on : Day, invoice_id : String, amount : Cents, entry_id : String

  # Money the customer got back, at the bank or from the service that took the deposit. `on` is the day it was posted to.
  value DepositRefund, id : String, on : Day, amount : Cents, line_id : String? = nil, movement_id : String? = nil, entry_id : String

  # Money a customer paid before there was an invoice for it. It is owed to them until it is used or paid back. It arrived
  # on a line of the bank or as a movement at a service, and `voided` when that was taken back.
  # `came_on` is the day the money came, an earlier one than `on` when its month was locked before anybody said what it was.
  # What is left of it is owed in the books since `owed_on`: the day it was posted to, or the last use or refund was taken back.
  value Deposit, id : String, customer_id : String, on : Day, came_on : Day, owed_on : Day, amount : Cents, line_id : String? = nil, movement_id : String? = nil,
    entry_id : String, voided : Bool, uses : Array(DepositUse) = [] of Northstar::DepositUse,
    refunds : Array(DepositRefund) = [] of Northstar::DepositRefund, revision : Int32 do
    # What can still be used, or paid back.
    def left : Cents
      voided ? 0_i64 : amount - settled
    end

    def settled : Cents
      uses.sum(0_i64, &.amount) + refunded
    end

    def refunded : Cents
      refunds.sum(0_i64, &.amount)
    end
  end
end
