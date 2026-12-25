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
        sql = "UPDATE logins SET totp_step = $3 WHERE org_id = $1 AND person_id = $2 AND totp_step < $3"
        return DATABASE.with_connection(&.exec(sql, @login.org_id, @login.person_id, step)).rows_affected == 1
      end
      sql = "DELETE FROM recovery_codes WHERE org_id = $1 AND person_id = $2 AND digest = $3"
      DATABASE.with_connection(&.exec(sql, @login.org_id, @login.person_id, Digest::SHA256.hexdigest(code))).rows_affected == 1
    end
  end
end
