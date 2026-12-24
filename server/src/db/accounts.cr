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
    # What one customer of an internet provider may hold, which is many addresses (a /48 of IPv6).
    TRIES_PER_NETWORK = 30
    MAILS_PER_NETWORK =  5
    # A right password is not forgotten here: checking one is work, whoever asks for it.
    CONFIRMATIONS  = 20
    RECOVERY_CODES = 10
    NOT_RIGHT      = "The email or the password is not right."

    # An office shares one address, so a large one needs more.
    class_getter tries_per_address : Int32 { Azu::Env.int("TRIES_PER_ADDRESS", 60) }
    LINK_GONE = "This link has been used or has expired. Ask for a new one."

    # Answers the token of a new session. `browser`: one this person signed in with before (`KnownBrowser`). It has a count
    # of its own, so nobody who guesses elsewhere can use up its tries.
    def sign_in(email : String, password : String, code : String?, address : String, network : String? = nil, browser : String? = nil) : String
      email = plain(email)
      Attempts.count("address", address, tries_per_address)
      if browser
        Attempts.count("sign-in", "#{email} browser #{browser}", TRIES_PER_EMAIL)
      else
        Attempts.count("sign-in", "#{email} #{address}", TRIES_PER_EMAIL)
        Attempts.count("sign-in", "#{email} #{network}", TRIES_PER_NETWORK) if network
        Attempts.count("sign-in", email, TRIES_FROM_ANYWHERE)
      end
      login = login_of(email)
      right = Passwords.right?(password, login.try(&.password_digest))
      Northstar.refuse("not_right", NOT_RIGHT) unless login && right
      check_code(login, code)
      if browser
        Attempts.forget("sign-in", "#{email} browser #{browser}")
      else
        Attempts.forget("sign-in", "#{email} #{address}")
        Attempts.forget("sign-in", "#{email} #{network}") if network
        Attempts.forget("sign-in", email)
      end
      while_unchanged(login) { Access.issue(login.org_id, login.person_id) }
    end

    # Sends a link if there is somebody to send it to.
    def forgot(email : String, address : String, network : String? = nil, browser : String? = nil) : Nil
      email = plain(email)
      Attempts.count("address", address, tries_per_address)
      if browser
        Attempts.count("forgot", "#{email} browser #{browser}", MAILS_PER_EMAIL)
      else
        Attempts.count("forgot", "#{email} #{address}", MAILS_PER_EMAIL)
        Attempts.count("forgot", "#{email} #{network}", MAILS_PER_NETWORK) if network
        Attempts.count("forgot", email, MAILS_FROM_ANYWHERE)
      end
      # Looking and writing take time only for a known address, so nobody waits for them.
      spawn(name: "forgot") do
        person_at(email).try { |person| send_link(person.org_id, person.id) }
      rescue ex
        Log.error(exception: ex) { "A link that was asked for was not sent" }
      end
    end

    # Who has this address: whoever joined with it, or else whoever was invited last.
    def person_at(email : String) : PersonRow?
      DATABASE.with_connection(&.query_one?(<<-SQL, email, as: {Int64, String})).try { |org_id, id| PersonRow.new(org_id: org_id, id: id) }
        SELECT org_id, id FROM people WHERE email = $1 AND kind = 'human' AND left_at IS NULL
        ORDER BY joined_at IS NULL, position DESC NULLS LAST, org_id DESC LIMIT 1
        SQL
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
    # Whoever offers this to strangers counts them first, with `look_at`.
    def use_link(token : String, password : String) : String?
      # Hashing is slow, so nobody gets it done without a link.
      Northstar.refuse("link_gone", LINK_GONE) unless Links.find(token)
      # Before the link is spent, so a weak password can be corrected.
      digest = Passwords.digest(password)
      DATABASE.transaction do
        link = Links.take(token)
        Northstar.refuse("link_gone", LINK_GONE) unless link && Access.person(link.org_id, link.person_id)
        join(link)
        DATABASE.with_connection(&.exec(<<-SQL, link.org_id, link.person_id, digest))
          INSERT INTO logins (org_id, person_id, password_digest) VALUES ($1, $2, $3)
          ON CONFLICT (org_id, person_id) DO UPDATE SET password_digest = $3
          SQL
        Access.end_all(link.org_id, link.person_id)
        Access.issue(link.org_id, link.person_id) unless login(link.org_id, link.person_id).try(&.totp_secret)
      end
    end

    # From here on the address is theirs. Only whoever reads its mail learns that it was taken.
    # Of two who do this at once with one address, the unique index `person_email_once` lets one through.
    private def join(link : LinkRow) : Nil
      taken = DATABASE.with_connection(&.query_one(<<-SQL, link.org_id, link.person_id, as: Bool))
        SELECT EXISTS (
          SELECT 1 FROM people JOIN people other ON other.email = people.email AND other.joined_at IS NOT NULL AND other.left_at IS NULL
          WHERE people.org_id = $1 AND people.id = $2 AND people.joined_at IS NULL
        )
        SQL
      Northstar.refuse("email_taken", "This address already signs in to another company. Ask to be invited with another one.") if taken
      DATABASE.with_connection(&.exec(<<-SQL, link.org_id, link.person_id, Azu::Clock.now))
        UPDATE people SET joined_at = $3 WHERE org_id = $1 AND id = $2 AND joined_at IS NULL
        SQL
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
      Attempts.count("confirm", who, CONFIRMATIONS)
      login = login(member.org_id, member.id)
      Northstar.refuse("wrong_state", "The people of a sample company have no passwords.") unless login
      Northstar.refuse("not_right", "The password is not right.") unless Passwords.right?(password, login.password_digest)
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
      person_at(email).try { |found| login(found.org_id, found.id) }
    end

    private def purpose(login : LoginRow) : String
      "totp/#{login.org_id}/#{login.person_id}"
    end

    private def company(org_id : Int64) : String
      DATABASE.query.from(:organizations).select(:name).where(id: org_id).first!(as: String)
    end

    # PostgreSQL keeps no null character, and no address has one.
    def plain(email : String) : String
      email.scrub.delete('\0').strip.downcase
    end
  end
end
