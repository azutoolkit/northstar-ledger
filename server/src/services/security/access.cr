require "digest/sha256"

module Northstar
  # Sessions. The browser holds a random token; the database keeps its SHA-256, so reading it does not let anyone in.
  module Access
    extend self

    LIFETIME = 14.days

    def issue(org_id : Int64, person_id : String) : String
      token = Random::Secure.urlsafe_base64(32)
      Records::AccessToken.add(org_id, digest: digest(token), person_id: person_id, expires_at: Azu::Clock.now + LIFETIME)
      token
    end

    # Who a token belongs to. In a sample company one visitor plays every person, so there `acting_as` chooses. In a real
    # one it must be the person who signed in: a page left open must not act for whoever signed in after.
    def member(token : String, acting_as : String? = nil) : Member?
      row = Records::AccessToken.with_digest(digest(token)).first(as: TokenRow)
      return if row.nil? || row.expires_at <= Azu::Clock.now
      playing = !acting_as.nil? && acting_as != row.person_id
      return if playing && !sample?(row.org_id)
      person = person(row.org_id, acting_as || row.person_id)
      Member.new(row.org_id, person, digest(token)) if person && !(playing && person.kind == "agent")
    end

    # Nobody who has left.
    def person(org_id : Int64, id : String) : Person?
      Records::Person.of(org_id).where(id: id, left_at: nil).first(as: Person)
    end

    def end_session(digest : String) : Nil
      Records::AccessToken.take(digest)
    end

    def end_all(org_id : Int64, person_id : String, except : String? = nil) : Nil
      ended = Records::AccessToken.remove(org_id).where(person_id: person_id)
      ended = ended.where("digest <> ?", except) if except
      ended.commit
    end

    def clean_up : Nil
      Records::AccessToken.remove_expired(Azu::Clock.now)
      Records::Link.remove_expired(Azu::Clock.now)
      Records::ConnectionAttempt.remove_expired(Azu::Clock.now)
    end

    # Only sample companies stand still in time.
    def sample?(org_id : Int64) : Bool
      !Records::Organization.of(org_id).query.select(:id).where_not_null(:fixed_now).first(as: Int64).nil?
    end

    private def digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end
  end
end
