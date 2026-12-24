require "../passwords/confirming"

module Northstar
  # Turns the second step off.
  class TwoSteps::DestroyService
    include Passwords::Confirming

    def call(member : Member, password : String) : Nil
      login = confirmed(member, password)
      Accounts.while_unchanged(login) do
        DATABASE.update.table(:logins).set(totp_secret: nil).where(org_id: login.org_id, person_id: login.person_id).commit
        DATABASE.delete.from(:recovery_codes).where(org_id: login.org_id, person_id: login.person_id).commit
      end
    end
  end
end
