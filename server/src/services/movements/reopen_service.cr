require "./changing"
require "../deposits/keeping"

module Northstar
  # Takes back what was said about a movement, so somebody can say something else.
  class Movements::ReopenService
    include CommandService
    include Movements::Changing
    include Deposits::Keeping

    def call(id : String, revision : Int32) : Movements::ChangeResponse
      movement = movement(id, revision)
      made = movement.posted || Northstar.refuse("wrong_state", "Nobody has said what this is.")
      Northstar.refuse("not_reversible", "This is matched to the bank. Undo the match first.") if movement.bank_line_id
      kept = movement.deposit_id.try { |deposit_id| @books.deposit(deposit_id) } if made.to == "deposit" && movement.amount > 0
      kept.try { |deposit| check_removable(deposit) }
      entry = @books.entry(made.entry_id) || Northstar.refuse("not_found", "The entry behind this is missing.")
      reversal = journal.reverse(entry, movement.id)
      owe_deposits_again(entry, reversal)
      if kept
        remove(kept)
        @books.give_back(movement, nil)
        # What it became is no more, but what it gives back it still gives back.
        movement = movement.copy_with(deposit_id: nil)
      end
      finish("reopen_movement", movement, nil, reversal)
    end
  end
end
