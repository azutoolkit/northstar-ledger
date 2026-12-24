require "./changing"

module Northstar
  # Takes back what was said about a movement, so somebody can say something else.
  class Movements::ReopenService
    include CommandService
    include Movements::Changing

    def call(id : String, revision : Int32) : Movements::ChangeResponse
      movement = movement(id, revision)
      made = movement.posted || Northstar.refuse("wrong_state", "Nobody has said what this is.")
      Northstar.refuse("not_reversible", "This is matched to the bank. Undo the match first.") if movement.bank_line_id
      entry = @books.entry(made.entry_id) || Northstar.refuse("not_found", "The entry behind this is missing.")
      finish("reopen_movement", movement, nil, journal.reverse(entry, movement.id))
    end
  end
end
