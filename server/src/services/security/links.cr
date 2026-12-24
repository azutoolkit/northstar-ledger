require "digest/sha256"

module Northstar
  # Links that arrive by email and let somebody choose a password. The database keeps their SHA-256.
  module Links
    extend self

    LASTING = {LinkKind::INVITATION => 7.days, LinkKind::RESET => 1.hour}

    GONE = "This link has been used or has expired. Ask for a new one."

    # Any earlier link of this person stops working. Somebody who has never chosen a password is invited again.
    def issue(org_id : Int64, person_id : String) : {LinkKind, String}
      kind = Accounts.login(org_id, person_id) ? LinkKind::RESET : LinkKind::INVITATION
      token = Random::Secure.urlsafe_base64(32)
      DATABASE.with_connection(&.exec(<<-SQL, org_id, person_id, kind.to_s, digest(token), Azu::Clock.now + LASTING[kind]))
        INSERT INTO links (org_id, person_id, kind, digest, expires_at) VALUES ($1, $2, $3, $4, $5)
        ON CONFLICT (org_id, person_id) DO UPDATE SET kind = $3, digest = $4, expires_at = $5
        SQL
      {kind, token}
    end

    # A link handed over in person takes the place of the mails still waiting to bring one: a mail that is written later
    # would end it. One that is being written right now is waited for, so the link made here is always the last.
    def print(org_id : Int64, person_id : String) : String
      DATABASE.transaction do
        DATABASE.with_connection(&.exec(<<-SQL, org_id, person_id))
          UPDATE job_outbox SET done_at = now()
          WHERE org_id = $1 AND kind = 'mail' AND done_at IS NULL AND input @> jsonb_build_object('letter', 'link', 'personId', $2::text)
          SQL
        issue(org_id, person_id).last
      end.as(String)
    end

    def find(token : String) : LinkRow?
      row = DATABASE.query.from(:links).where(digest: digest(token)).first(as: LinkRow)
      row if row && row.expires_at > Azu::Clock.now
    end

    # Of two who use the same link at once, one gets it.
    def take(token : String) : LinkRow?
      return unless row = find(token)
      row if DATABASE.with_connection(&.exec("DELETE FROM links WHERE digest = $1", digest(token))).rows_affected == 1
    end

    private def digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end
  end
end
