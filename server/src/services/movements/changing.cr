module Northstar
  # What saying what a movement was, and taking that back, share.
  module Movements::Changing
    private def movement(id : String, revision : Int32) : Movement
      movement = @books.movement(id) || Northstar.refuse("not_found", "This is not in the books.")
      Northstar.refuse("stale", "This changed while you were looking. Review it again.") if movement.revision != revision
      movement
    end

    private def finish(did : String, movement : Movement, posted : MovementPosted?, entry : JournalEntry) : Movements::ChangeResponse
      changed = movement.copy_with(posted: posted, revision: movement.revision + 1)
      @books.save_movement(changed)
      Movements::ChangeResponse.new(did: did, movement: changed, entry: entry)
    end
  end
end
