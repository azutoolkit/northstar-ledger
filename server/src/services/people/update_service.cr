require "./changing"

module Northstar
  # Changes what somebody may do.
  class People::UpdateService
    include CommandService
    include People::Changing

    def call(id : String, access : AccessLevel) : TeamMember
      check_owner
      person = person(id)
      check_somebody_stays(person) unless access.owner?
      Records::Person.change(@books.org_id).set(access: access.to_s, role: access.to_s.capitalize).where(id: id).commit
      take_back_approvals(id) if access.viewer?
      TeamMember.new(person: person(id), joined: !login(person).nil?)
    end
  end
end
