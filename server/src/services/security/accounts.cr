module Northstar
  # Who has which address, and how they sign in.
  module Accounts
    extend self

    # An office shares one address, so a large one needs more.
    class_getter tries_per_address : Int32 { Azu::Env.int("TRIES_PER_ADDRESS", 60) }

    # Who has this address: whoever joined with it, or else whoever was invited last.
    def person_at(email : String) : PersonRow?
      DATABASE.with_connection(&.query_one?(<<-SQL, email, as: {Int64, String})).try { |org_id, id| PersonRow.new(org_id: org_id, id: id) }
        SELECT org_id, id FROM people WHERE email = $1 AND kind = 'human' AND left_at IS NULL
        ORDER BY joined_at IS NULL, position DESC NULLS LAST, org_id DESC LIMIT 1
        SQL
    end

    def login(org_id : Int64, person_id : String) : LoginRow?
      DATABASE.query.from(:logins).where(org_id: org_id, person_id: person_id).first(as: LoginRow)
    end

    # Checking a password takes long enough for it to be replaced meanwhile. Whoever knew only the old one gets nothing.
    def while_unchanged(login : LoginRow, & : -> T) : T forall T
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

    # What the secret of an authenticator app is sealed for.
    def purpose(login : LoginRow) : String
      "totp/#{login.org_id}/#{login.person_id}"
    end

    # A link is made when its mail is written, so none waits in the list of work.
    def send_link(org_id : Int64, person_id : String) : Nil
      Work::Outbox.add(org_id, "mail", "link-#{person_id}-#{Random::Secure.hex(8)}", {letter: "link", personId: person_id})
    end

    # PostgreSQL keeps no null character, and no address has one.
    def plain(email : String) : String
      email.scrub.delete('\0').strip.downcase
    end
  end
end
