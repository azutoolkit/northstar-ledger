require "./changing"

module Northstar
  # Invites somebody by email.
  class People::CreateService
    include CommandService
    include People::Changing

    INVITATIONS = 20

    # Each one sends mail to an address the owner types. Counted before the company is locked: a count inside would be
    # undone along with a refused invitation, and trying would be free.
    def self.count_invitation(org_id : Int64) : Nil
      Attempts.count("invite", org_id.to_s, INVITATIONS)
    rescue ex : Attempts::TooMany
      Northstar.refuse("too_many_attempts", ex.message.to_s)
    end

    def call(name : String, email : String, access : AccessLevel) : TeamMember
      check_owner
      id = Companies.add_person(@books.org_id, name, email, access)
      Accounts.send_link(@books.org_id, id)
      TeamMember.new(person: person(id), joined: false)
    end
  end
end
