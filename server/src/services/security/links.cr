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
      Records::Link.put(org_id, [{person_id: person_id, kind: kind.to_s, digest: digest(token), expires_at: Azu::Clock.now + LASTING[kind]}],
        by: [:person_id], update: [:kind, :digest, :expires_at])
      {kind, token}
    end

    # A link handed over in person takes the place of the mails still waiting to bring one: a mail that is written later
    # would end it. One that is being written right now is waited for, so the link made here is always the last.
    def print(org_id : Int64, person_id : String) : String
      DATABASE.transaction do
        Queries::Work.drop_link_mails(org_id, person_id)
        issue(org_id, person_id).last
      end.as(String)
    end

    def find(token : String) : LinkRow?
      row = Records::Link.with_digest(digest(token)).first(as: LinkRow)
      row if row && row.expires_at > Azu::Clock.now
    end

    # Of two who use the same link at once, one gets it.
    def take(token : String) : LinkRow?
      return unless row = find(token)
      row if Records::Link.take(digest(token))
    end

    private def digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end
  end
end
