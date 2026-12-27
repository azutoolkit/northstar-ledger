require "../passwords/confirming"

module Northstar
  # Turns the second step off. That takes both, or a stolen password would be enough after all.
  class TwoSteps::DestroyService
    include Passwords::Confirming

    def call(member : Member, password : String, code : String?) : Nil
      login = confirmed(member, password)
      TwoSteps::CheckService.new(login).call(code)
      Accounts.while_unchanged(login) do
        Records::Login.change(login.org_id).set(totp_secret: nil).where(person_id: login.person_id).commit
        Records::RecoveryCode.remove(login.org_id).where(person_id: login.person_id).commit
      end
    end
  end
end
