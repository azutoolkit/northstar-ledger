module Northstar
  # Asks for the password again.
  module Passwords::Confirming
    # A right password is not forgotten here: checking one is work, whoever asks for it.
    CONFIRMATIONS = 20

    # An open session is not enough for what protects the account: somebody may have walked up to the screen.
    private def confirmed(member : Member, password : String) : LoginRow
      who = "#{member.org_id}/#{member.id}"
      Attempts.count("confirm", who, CONFIRMATIONS)
      login = Accounts.login(member.org_id, member.id)
      Northstar.refuse("wrong_state", "The people of a sample company have no passwords.") unless login
      Northstar.refuse("not_right", "The password is not right.") unless Passwords.right?(password, login.password_digest)
      login
    end
  end
end
