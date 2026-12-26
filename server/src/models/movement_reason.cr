module Northstar
  # What money that moved at a service was.
  abstract struct MovementReason
    include JSON::Serializable
    extend JsonText

    use_json_discriminator "kind", {return: ReturnReason, deposit: DepositReason, account: AccountReason}
  end

  # Money given back to a customer.
  struct ReturnReason < MovementReason
    getter kind : String = "return"
  end

  # A deposit that came or went back. Whose it is has to be said for one that came.
  struct DepositReason < MovementReason
    getter kind : String = "deposit"
    @[JSON::Field(key: "customerId")]
    getter customer_id : String?

    def initialize(@customer_id)
    end
  end

  # Anything else that has an account of its own.
  struct AccountReason < MovementReason
    getter kind : String = "account"
    getter account : String
  end
end
