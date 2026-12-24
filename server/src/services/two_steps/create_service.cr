require "../passwords/confirming"
require "digest/sha256"

module Northstar
  # Turns the second step on, once a code proves that the app has the secret. Answers the recovery codes, which are never shown again.
  class TwoSteps::CreateService
    include Passwords::Confirming

    RECOVERY_CODES = 10

    def call(member : Member, password : String, secret : String, code : String) : Array(String)
      login = confirmed(member, password)
      Northstar.refuse("wrong_state", "Codes are already on.") if login.totp_secret
      unless secret.matches?(/\A[A-Z2-7]{32}\z/) && (step = OneTimeCodes.step_of(code, secret, 0_i64, Azu::Clock.now))
        Northstar.refuse("wrong_code", "This code is not right. Check the clock of your phone.")
      end
      codes = Array.new(RECOVERY_CODES) { OneTimeCodes.new_secret[0, 16].downcase }
      Accounts.while_unchanged(login) do
        DATABASE.update.table(:logins).set(totp_secret: Sealed.seal(secret, Accounts.purpose(login)), totp_step: step)
          .where(org_id: login.org_id, person_id: login.person_id).commit
        codes.each do |recovery|
          DATABASE.insert.into(:recovery_codes).values(org_id: login.org_id, person_id: login.person_id, digest: Digest::SHA256.hexdigest(recovery)).commit
        end
        Access.end_all(login.org_id, login.person_id, except: member.session)
      end
      codes.map(&.gsub(/.{4}(?=.)/, "\\0-"))
    end
  end
end
