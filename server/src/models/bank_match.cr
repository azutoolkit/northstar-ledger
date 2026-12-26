module Northstar
  value BillAllocation, bill_id : String, amount : Cents

  value CreditAllocation, credit_id : String, amount : Cents

  value Allocation, invoice_id : String, amount : Cents

  value DepositAllocation, deposit_id : String, amount : Cents

  # What is for no invoice, and the deposit request it pays, if there was one.
  value KeptDeposit, customer_id : String, amount : Cents, request_id : String? = nil

  # What a bank line turned out to be.
  abstract struct BankMatch
    include JSON::Serializable
    extend JsonText

    use_json_discriminator "kind", {clearing: ClearingMatch, invoices: InvoicesMatch, bills: BillsMatch, payout: PayoutMatch, returned: ReturnedMatch, refunded: RefundedMatch, paid_back: PaidBackMatch, account: AccountMatch, cancel: CancelMatch}
  end

  # Money already in the books that was on its way.
  struct ClearingMatch < BankMatch
    getter kind : String = "clearing"
    @[JSON::Field(key: "itemIds")]
    getter item_ids : Array(String)
    @[JSON::Field(key: "acceptFee")]
    getter? accept_fee : Bool

    def initialize(@item_ids, @accept_fee)
    end
  end

  # Customers paid, and nobody has recorded it yet. What is for no invoice is kept as a deposit.
  struct InvoicesMatch < BankMatch
    getter kind : String = "invoices"
    getter allocations : Array(Allocation)
    getter deposit : KeptDeposit?

    def initialize(@allocations, @deposit = nil)
    end
  end

  # Vendors were paid, and nobody has recorded it yet.
  struct BillsMatch < BankMatch
    getter kind : String = "bills"
    getter allocations : Array(BillAllocation)

    def initialize(@allocations)
    end
  end

  # Everything in a payout of a service.
  struct PayoutMatch < BankMatch
    getter kind : String = "payout"
    @[JSON::Field(key: "payoutId")]
    getter payout_id : String

    def initialize(@payout_id)
    end
  end

  # A payment to a vendor that did not arrive.
  struct ReturnedMatch < BankMatch
    getter kind : String = "returned"
    @[JSON::Field(key: "paymentId")]
    getter payment_id : String

    def initialize(@payment_id)
    end
  end

  # A vendor paid credits out instead of having them used.
  struct RefundedMatch < BankMatch
    getter kind : String = "refunded"
    getter allocations : Array(CreditAllocation)

    def initialize(@allocations)
    end
  end

  # Customers got deposits back.
  struct PaidBackMatch < BankMatch
    getter kind : String = "paid_back"
    getter allocations : Array(DepositAllocation)

    def initialize(@allocations)
    end
  end

  # Something with no document, such as a bank fee.
  struct AccountMatch < BankMatch
    getter kind : String = "account"
    getter account : String
  end

  # The bank took a line back, and the two undo each other. Both carry this, and nothing is posted.
  struct CancelMatch < BankMatch
    getter kind : String = "cancel"
    @[JSON::Field(key: "lineId")]
    getter line_id : String

    def initialize(@line_id)
    end
  end
end
