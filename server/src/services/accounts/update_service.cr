require "./naming"

module Northstar
  # Renames an account, retires it, or brings it back.
  class Accounts::UpdateService
    include CommandService
    include Accounts::Naming

    def call(code : String, name typed : String?, retired wanted : Bool?) : Accounts::ChangeResponse
      check_owner
      account = known(code)
      name = typed ? name(code, typed) : account.name
      retired = wanted.nil? ? account.retired || false : wanted
      check_retiring(account) if retired && !account.retired
      changed = account.copy_with(name: name, retired: retired || nil)
      @books.save_account(changed)
      Accounts::ChangeResponse.new(kind: "account_changed", account: changed)
    end

    private def check_retiring(account : Account) : Nil
      Northstar.refuse("wrong_state", "Northstar posts to #{account.name} by itself, so it cannot be retired.") if account.code.in?(Chart::NEEDED)
      check_waiting(account)
    end
  end
end
