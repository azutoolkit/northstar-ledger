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
end
