require "./changing"

module Northstar
  # Ends somebody's access. They are out at once. What they did stays, with their name.
  class People::DestroyService
    include CommandService
    include People::Changing

    def call(id : String) : Nil
      check_owner
      person = person(id)
      check_somebody_stays(person)
      Records::Person.change(@books.org_id).set(left_at: @books.now).where(id: id).commit
      Records::Link.remove(@books.org_id).where(person_id: id).commit
      take_back_approvals(id)
      Access.end_all(@books.org_id, id)
    end
  end
end
