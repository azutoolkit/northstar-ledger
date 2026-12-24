require "./confirming"

module Northstar
  # Changes one's own password, which ends every other session.
  class Passwords::UpdateService
    include Passwords::Confirming

    def call(member : Member, password : String, new_password : String) : Nil
      login = confirmed(member, password)
      digest = Passwords.digest(new_password)
      Accounts.while_unchanged(login) do
        DATABASE.update.table(:logins).set(password_digest: digest).where(org_id: login.org_id, person_id: login.person_id).commit
        # A link that was asked for before would still open the door.
        DATABASE.delete.from(:links).where(org_id: login.org_id, person_id: login.person_id).commit
        Access.end_all(login.org_id, login.person_id, except: member.session)
      end
    end
  end
end
