require "./changing"

module Northstar
  # Sends a new invitation. The one before stops working.
  class People::InviteAgainService
    include CommandService
    include People::Changing

    def call(id : String) : TeamMember
      check_owner
      person = person(id)
      Northstar.refuse("wrong_state", "#{person.name} has joined already.") if login(person)
      Accounts.send_link(@books.org_id, id)
      TeamMember.new(person: person, joined: false)
    end
  end
end
