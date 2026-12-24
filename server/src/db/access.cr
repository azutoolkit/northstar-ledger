require "digest/sha256"
require "./schema"

module Northstar
  # Someone who works in one organization's books.
  class Member < Azu::Auth::Identity
    getter org_id : Int64
    getter? agent : Bool

    def initialize(@org_id : Int64, person : Person)
      @agent = person.kind == "agent"
      super(person.id, name: person.name)
    end
  end

  value TokenRow, org_id : Int64, person_id : String, expires_at : Time

  # Bearer tokens. The database keeps their SHA-256, so reading it does not let anyone in.
  module Access
    extend self

    LIFETIME = 30.days

    def issue(org_id : Int64, person_id : String) : String
      token = "nsl_#{Random::Secure.urlsafe_base64(32)}"
      DATABASE.insert.into(:access_tokens)
        .values(digest: digest(token), org_id: org_id, person_id: person_id, expires_at: Azu::Clock.now + LIFETIME).commit
      token
    end

    def member(token : String) : Member?
      row = DATABASE.query.from(:access_tokens).where(digest: digest(token)).first(as: TokenRow)
      return if row.nil? || row.expires_at <= Azu::Clock.now
      person = DATABASE.query.from(:people).where(org_id: row.org_id, id: row.person_id).first(as: Person)
      person.try { |found| Member.new(row.org_id, found) }
    end

    private def digest(token : String) : String
      Digest::SHA256.hexdigest(token)
    end
  end
end
