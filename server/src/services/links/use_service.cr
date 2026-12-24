module Northstar
  # Chooses a password. Every open session of this person ends. Answers a new one, unless a code is needed too: the
  # link proves who reads the mail, and not who holds the phone.
  # Whoever offers this to strangers counts them first, with `Links::ShowService`.
  class Links::UseService
    def call(token : String, password : String) : String?
      # Hashing is slow, so nobody gets it done without a link.
      Northstar.refuse("link_gone", Links::GONE) unless Links.find(token)
      # Before the link is spent, so a weak password can be corrected.
      digest = Passwords.digest(password)
      DATABASE.transaction do
        link = Links.take(token)
        Northstar.refuse("link_gone", Links::GONE) unless link && Access.person(link.org_id, link.person_id)
        join(link)
        DATABASE.with_connection(&.exec(<<-SQL, link.org_id, link.person_id, digest))
          INSERT INTO logins (org_id, person_id, password_digest) VALUES ($1, $2, $3)
          ON CONFLICT (org_id, person_id) DO UPDATE SET password_digest = $3
          SQL
        Access.end_all(link.org_id, link.person_id)
        Access.issue(link.org_id, link.person_id) unless Accounts.login(link.org_id, link.person_id).try(&.totp_secret)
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
  end
end
