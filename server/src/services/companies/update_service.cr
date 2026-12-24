require "./reality"

module Northstar
  # Changes what the company is called.
  class Companies::UpdateService
    include CommandService
    include Companies::Reality

    def call(typed : String) : Companies::UpdateResponse
      Northstar.refuse("not_allowed", "Only an owner can rename the company.") unless @books.owner?(@actor_id)
      check_real("A sample company keeps its name.")
      name = Names.clean(typed, Companies::LONGEST_NAME) || Northstar.refuse("invalid_input", "Give a name of up to #{Companies::LONGEST_NAME} characters, without a link.")
      DATABASE.update.table(:organizations).set(name: name).where(id: @books.org_id).commit
      Companies::UpdateResponse.new(name: name)
    end
  end
end
