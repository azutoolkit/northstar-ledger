require "./naming"

module Northstar
  # Removes an account the company added and never used.
  class Accounts::DestroyService
    include CommandService
    include Accounts::Naming

    def call(code : String) : Accounts::ChangeResponse
      check_owner
      account = known(code)
      Northstar.refuse("wrong_state", "Accounts that came with Northstar can be retired, but not removed.") unless Chart.own?(code)
      check_waiting(account)
      Northstar.refuse("wrong_state", "These books name #{account.name} already, so it can only be retired.") if @books.account_named?(code)
      @books.remove_account(code)
      Accounts::ChangeResponse.new(kind: "account_removed", account: account)
    end
  end
end
