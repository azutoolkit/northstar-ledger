require "./access"
require "./attempts"
require "./links"
require "./one_time_codes"
require "./passwords"
require "./sealed"
require "../work/outbox"

module Northstar
  value LoginRow, org_id : Int64, person_id : String, password_digest : String, totp_secret : String?, totp_step : Int64

  # What somebody sees before they use a link.
  value LinkShown, kind : LinkKind, name : String, email : String, company : String

  # Who may get in, and how. Answers to strangers never say whether an email has an account.
  module Accounts
    extend self

    TRIES_PER_EMAIL = 10
    MAILS_PER_EMAIL =  3
    # What all addresses together may try for one email. Few would let a stranger keep its owner out.
    TRIES_FROM_ANYWHERE = 100
    MAILS_FROM_ANYWHERE =  10
    RECOVERY_CODES      =  10
    NOT_RIGHT           = "The email or the password is not right."

    # An office shares one address, so a large one needs more.
    class_getter tries_per_address : Int32 { Azu::Env.int("TRIES_PER_ADDRESS", 60) }
    LINK_GONE = "This link has been used or has expired. Ask for a new one."

    # Answers the token of a new session.
    def sign_in(email : String, password : String, code : String?, address : String) : String
      email = plain(email)
      Attempts.count("address", address, tries_per_address)
      Attempts.count("sign-in", "#{email} #{address}", TRIES_PER_EMAIL)
      Attempts.count("sign-in", email, TRIES_FROM_ANYWHERE)
      login = login_of(email)
      right = Passwords.right?(password, login.try(&.password_digest))
      Northstar.refuse("not_right", NOT_RIGHT) unless login && right
      check_code(login, code)
      Attempts.forget("sign-in", "#{email} #{address}")
      Attempts.forget("sign-in", email)
      while_unchanged(login) { Access.issue(login.org_id, login.person_id) }
    end

    # Sends a link if there is somebody to send it to.
    def forgot(email : String, address : String) : Nil
      email = plain(email)
      Attempts.count("address", address, tries_per_address)
      Attempts.count("forgot", "#{email} #{address}", MAILS_PER_EMAIL)
      Attempts.count("forgot", email, MAILS_FROM_ANYWHERE)
      person = DATABASE.query.from(:people).where(email: email, kind: "human", left_at: nil).first(as: PersonRow)
      send_link(person.org_id, person.id) if person
    end

    # A link is made when its mail is written, so none waits in the list of work.
    def send_link(org_id : Int64, person_id : String) : Nil
      Work::Outbox.add(org_id, "mail", "link-#{person_id}-#{Random::Secure.hex(8)}", {letter: "link", personId: person_id})
    end

    def look_at(token : String, address : String) : LinkShown
      Attempts.count("address", address, tries_per_address)
      link = Links.find(token)
      person = link.try { |found| Access.person(found.org_id, found.person_id) }
      email = person.try(&.email)
      Northstar.refuse("link_gone", LINK_GONE) unless link && person && email
      LinkShown.new(kind: link.kind, name: person.name, email: email, company: company(link.org_id))
    end

    # Chooses a password. Every open session of this person ends. Answers a new one, unless a code is needed too: the
    # link proves who reads the mail, and not who holds the phone.
    def use_link(token : String, password : String, address : String) : String?
      Attempts.count("address", address, tries_per_address)
      # Hashing is slow, so nobody gets it done without a link.
      Northstar.refuse("link_gone", LINK_GONE) unless Links.find(token)
      # Before the link is spent, so a weak password can be corrected.
      digest = Passwords.digest(password)
      DATABASE.transaction do
        link = Links.take(token)
        Northstar.refuse("link_gone", LINK_GONE) unless link && Access.person(link.org_id, link.person_id)
        DATABASE.with_connection(&.exec(<<-SQL, link.org_id, link.person_id, digest))
          INSERT INTO logins (org_id, person_id, password_digest) VALUES ($1, $2, $3)
          ON CONFLICT (org_id, person_id) DO UPDATE SET password_digest = $3
          SQL
        Access.end_all(link.org_id, link.person_id)
        Access.issue(link.org_id, link.person_id) unless login(link.org_id, link.person_id).try(&.totp_secret)
      end
    end

    def login(org_id : Int64, person_id : String) : LoginRow?
      DATABASE.query.from(:logins).where(org_id: org_id, person_id: person_id).first(as: LoginRow)
    end

    # --- The second step

    # Turns the second step on, once a code proves that the app has the secret. Answers the recovery codes, which are never shown again.
    def turn_on(member : Member, password : String, secret : String, code : String) : Array(String)
      login = confirmed(member, password)
      Northstar.refuse("wrong_state", "Codes are already on.") if login.totp_secret
      unless secret.matches?(/\A[A-Z2-7]{32}\z/) && (step = OneTimeCodes.step_of(code, secret, 0_i64, Azu::Clock.now))
        Northstar.refuse("wrong_code", "This code is not right. Check the clock of your phone.")
      end
      codes = Array.new(RECOVERY_CODES) { OneTimeCodes.new_secret[0, 16].downcase }
      while_unchanged(login) do
        DATABASE.update.table(:logins).set(totp_secret: Sealed.seal(secret, purpose(login)), totp_step: step)
          .where(org_id: login.org_id, person_id: login.person_id).commit
        codes.each do |recovery|
          DATABASE.insert.into(:recovery_codes).values(org_id: login.org_id, person_id: login.person_id, digest: Digest::SHA256.hexdigest(recovery)).commit
        end
        Access.end_all(login.org_id, login.person_id, except: member.session)
      end
      codes.map(&.gsub(/.{4}(?=.)/, "\\0-"))
    end

    def turn_off(member : Member, password : String) : Nil
      login = confirmed(member, password)
      while_unchanged(login) do
        DATABASE.update.table(:logins).set(totp_secret: nil).where(org_id: login.org_id, person_id: login.person_id).commit
        DATABASE.delete.from(:recovery_codes).where(org_id: login.org_id, person_id: login.person_id).commit
      end
    end

    def change_password(member : Member, password : String, new_password : String) : Nil
      login = confirmed(member, password)
      digest = Passwords.digest(new_password)
      while_unchanged(login) do
        DATABASE.update.table(:logins).set(password_digest: digest).where(org_id: login.org_id, person_id: login.person_id).commit
        # A link that was asked for before would still open the door.
        DATABASE.delete.from(:links).where(org_id: login.org_id, person_id: login.person_id).commit
        Access.end_all(login.org_id, login.person_id, except: member.session)
      end
    end

    # An open session is not enough for what protects the account: somebody may have walked up to the screen.
    private def confirmed(member : Member, password : String) : LoginRow
      who = "#{member.org_id}/#{member.id}"
      Attempts.count("confirm", who, TRIES_PER_EMAIL)
      login = login(member.org_id, member.id)
      Northstar.refuse("wrong_state", "The people of a sample company have no passwords.") unless login
      Northstar.refuse("not_right", "The password is not right.") unless Passwords.right?(password, login.password_digest)
      Attempts.forget("confirm", who)
      login
    end

    # Checking a password takes long enough for it to be replaced meanwhile. Whoever knew only the old one gets nothing.
    private def while_unchanged(login : LoginRow, & : -> T) : T forall T
      DATABASE.transaction do
        same = DATABASE.with_connection(&.query_one?(<<-SQL, login.org_id, login.person_id, login.password_digest, login.totp_secret, as: String))
          SELECT person_id FROM logins
          WHERE org_id = $1 AND person_id = $2 AND password_digest = $3 AND totp_secret IS NOT DISTINCT FROM $4
          FOR UPDATE
          SQL
        Northstar.refuse("not_right", "Your password or your codes changed a moment ago. Try again.") unless same
        yield
      end.as(T)
    end

    private def check_code(login : LoginRow, code : String?) : Nil
      return unless sealed = login.totp_secret
      code = code.try(&.downcase.gsub(/[^a-z0-9]/, "")).presence
      Northstar.refuse("code_required", "Enter the code from your authenticator app.") unless code
      # Only somebody with the password gets here, so this locks out nobody else's guesses.
      who = "#{login.org_id}/#{login.person_id}"
      Attempts.count("code", who, TRIES_PER_EMAIL)
      secret = Sealed.open(sealed, purpose(login))
      Northstar.refuse("wrong_code", "This code is not right, or it was used already.") unless spend(login, secret, code)
      Attempts.forget("code", who)
    end

    # The condition on the row lets one of two win who send the same code at once.
    private def spend(login : LoginRow, secret : String, code : String) : Bool
      if step = OneTimeCodes.step_of(code, secret, login.totp_step, Azu::Clock.now)
        sql = "UPDATE logins SET totp_step = $3 WHERE org_id = $1 AND person_id = $2 AND totp_step < $3"
        return DATABASE.with_connection(&.exec(sql, login.org_id, login.person_id, step)).rows_affected == 1
      end
      sql = "DELETE FROM recovery_codes WHERE org_id = $1 AND person_id = $2 AND digest = $3"
      DATABASE.with_connection(&.exec(sql, login.org_id, login.person_id, Digest::SHA256.hexdigest(code))).rows_affected == 1
    end

    private def login_of(email : String) : LoginRow?
      person = DATABASE.query.from(:people).where(email: email, kind: "human", left_at: nil).first(as: PersonRow)
      person.try { |found| login(found.org_id, found.id) }
    end

    private def purpose(login : LoginRow) : String
      "totp/#{login.org_id}/#{login.person_id}"
    end

    private def company(org_id : Int64) : String
      DATABASE.query.from(:organizations).select(:name).where(id: org_id).first!(as: String)
    end

    def plain(email : String) : String
      email.strip.downcase
    end
  end
end
