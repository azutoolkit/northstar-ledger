module Northstar
  # What the changes to the list of accounts share. The number, and with it the kind of account, never changes.
  module Accounts::Naming
    LONGEST_NAME = 60

    private def check_owner : Nil
      Northstar.refuse("not_allowed", "Only an owner can change the accounts.") unless @books.owner?(@actor_id)
    end

    private def known(code : String) : Account
      @books.chart.find?(code) || Northstar.refuse("not_found", "There is no account #{code}.")
    end

    private def name(code : String, typed : String) : String
      name = Names.clean(typed, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give the account a name of up to #{LONGEST_NAME} characters, without a link.")
      same = @books.chart.find { |other| other.code != code && other.name.downcase == name.downcase }
      Northstar.refuse("invalid_input", "#{same.code} is called #{same.name} already.") if same
      name
    end

    # Whatever is still to be posted would fail with an account nobody can use.
    private def check_waiting(account : Account) : Nil
      waiting = "A bill that waits in the queue" if @books.proposal_waits_with?(account.code)
      waiting ||= "A draft invoice" if @books.draft_waits_with?(account.code)
      Northstar.refuse("wrong_state", "#{waiting} uses #{account.name}. Change it there first.") if waiting
    end
  end
end
