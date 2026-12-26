require "digest/sha256"

module Northstar
  # Asks for the code of somebody's authenticator app, if they use one. A code works once.
  class TwoSteps::CheckService
    TRIES = 10

    def initialize(@login : LoginRow)
    end

    def call(code : String?) : Nil
      count(code)
      check(code)
      forget
    end

    # A try counts whatever comes of it, so this must not be part of what a refusal undoes.
    def count(code : String?) : Nil
      return unless @login.totp_secret
      Northstar.refuse("code_required", "Enter the code from your authenticator app.") unless plain(code)
      Attempts.count("code", who, TRIES)
    end

    def check(code : String?) : Nil
      return unless sealed = @login.totp_secret
      typed = plain(code) || Northstar.refuse("code_required", "Enter the code from your authenticator app.")
      secret = Sealed.open(sealed, Accounts.purpose(@login))
      Northstar.refuse("wrong_code", "This code is not right, or it was used already.") unless spend(secret, typed)
    end

    def forget : Nil
      Attempts.forget("code", who)
    end

    private def who : String
      "#{@login.org_id}/#{@login.person_id}"
    end

    private def plain(code : String?) : String?
      code.try(&.downcase.gsub(/[^a-z0-9]/, "")).presence
    end

    # The condition on the row lets one of two win who send the same code at once.
    private def spend(secret : String, code : String) : Bool
      if step = OneTimeCodes.step_of(code, secret, @login.totp_step, Azu::Clock.now)
        spent = Records::Login.change(@login.org_id).set(totp_step: step).where(person_id: @login.person_id).where("totp_step < ?", step)
        return spent.commit.rows_affected == 1
      end
      Records::RecoveryCode.remove(@login.org_id).where(person_id: @login.person_id, digest: Digest::SHA256.hexdigest(code)).commit.rows_affected == 1
    end
  end
end
