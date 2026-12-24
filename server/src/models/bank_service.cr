module Northstar
  # The services that tell what happened in a bank account. A company uses one at a time.
  module BankService
    # In the order in which they are offered.
    NAMES = {"plaid" => "Your bank", "mercury" => "Mercury"}
  end
end
