module Northstar
  # What money that moved at a service was.
  abstract struct MovementReason
    include JSON::Serializable
    extend JsonText

    use_json_discriminator "kind", {return: ReturnReason, account: AccountReason}
  end

  # Money given back to a customer.
  struct ReturnReason < MovementReason
    getter kind : String = "return"
  end

  # Anything else that has an account of its own.
  struct AccountReason < MovementReason
    getter kind : String = "account"
    getter account : String
  end
end
