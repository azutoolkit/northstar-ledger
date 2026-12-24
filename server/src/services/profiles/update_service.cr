require "../people/changing"

module Northstar
  # Changes one's own name. Approvals are shown by name, so nobody may take one that stands beside older ones.
  class Profiles::UpdateService
    include CommandService
    include People::Changing

    def call(typed : String) : Nil
      check_real("The people of a sample company stay as they are.")
      name = Names.clean(typed, Companies::LONGEST_NAME) || Northstar.refuse("invalid_input", "Give a name of up to #{Companies::LONGEST_NAME} characters, without a link.")
      person(@actor_id)
      wanted = spoken(name)
      if @books.people.any? { |other| other.id != @actor_id && spoken(other.name) == wanted }
        Northstar.refuse("invalid_input", "Somebody here is or was called #{name}. Choose a name that tells you apart.")
      end
      DATABASE.update.table(:people).set(name: name).where(org_id: @books.org_id, id: @actor_id).commit
    end

    # The name without what a reader would overlook.
    private def spoken(name : String) : String
      name.unicode_normalize(:nfkc).downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip.presence || name
    end
  end
end
