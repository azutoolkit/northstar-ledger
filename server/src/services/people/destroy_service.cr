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
      DATABASE.update.table(:people).set(left_at: @books.now).where(org_id: @books.org_id, id: id).commit
      DATABASE.delete.from(:links).where(org_id: @books.org_id, person_id: id).commit
      take_back_approvals(id)
      Access.end_all(@books.org_id, id)
    end
  end
end
