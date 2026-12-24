require "digest/sha256"
require "./schema"

module Northstar
  # Someone who works in one organization's books.
  class Member < Azu::Auth::Identity
    getter org_id : Int64
    getter? agent : Bool
    # Which of their sessions this is.
    getter session : String

    def initialize(@org_id : Int64, person : Person, @session : String)
      @agent = person.kind == "agent"
      super(person.id, name: person.name, roles: [person.access].compact.map(&.to_s.downcase), auth_scheme: :cookie)
    end
  end

  value TokenRow, org_id : Int64, person_id : String, expires_at : Time
  value PersonRow, org_id : Int64, id : String

  # Sessions. The browser holds a random token; the database keeps its SHA-256, so reading it does not let anyone in.
  module Access
    extend self

    LIFETIME = 14.days

    def issue(org_id : Int64, person_id : String) : String
      token = Random::Secure.urlsafe_base64(32)
      DATABASE.insert.into(:access_tokens)
        .values(digest: digest(token), org_id: org_id, person_id: person_id, expires_at: Azu::Clock.now + LIFETIME).commit
      token
    end

    # Who a token belongs to. In a sample company one visitor plays every person, so there `acting_as` chooses. In a real
    # one it must be the person who signed in: a page left open must not act for whoever signed in after.
    def member(token : String, acting_as : String? = nil) : Member?
      row = DATABASE.query.from(:access_tokens).where(digest: digest(token)).first(as: TokenRow)
      return if row.nil? || row.expires_at <= Azu::Clock.now
      playing = !acting_as.nil? && acting_as != row.person_id
      return if playing && !sample?(row.org_id)
      person = person(row.org_id, acting_as || row.person_id)
      Member.new(row.org_id, person, digest(token)) if person && !(playing && person.kind == "agent")
    end

    # Nobody who has left.
    def person(org_id : Int64, id : String) : Person?
      DATABASE.query.from(:people).where(org_id: org_id, id: id, left_at: nil).first(as: Person)
    end

    def end_session(digest : String) : Nil
      DATABASE.delete.from(:access_tokens).where(digest: digest).commit
    end

    def end_all(org_id : Int64, person_id : String, except : String? = nil) : Nil
      ended = DATABASE.delete.from(:access_tokens).where(org_id: org_id, person_id: person_id)
      ended = ended.where("digest <> ?", except) if except
      ended.commit
    end

    def clean_up : Nil
      DATABASE.with_connection(&.exec("DELETE FROM access_tokens WHERE expires_at <= $1", Azu::Clock.now))
      DATABASE.with_connection(&.exec("DELETE FROM links WHERE expires_at <= $1", Azu::Clock.now))
    end

    # Only sample companies stand still in time.
    def sample?(org_id : Int64) : Bool
      !DATABASE.query.from(:organizations).select(:id).where(id: org_id).where_not_null(:fixed_now).first(as: Int64).nil?
    end

    private def digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end
  end
end
