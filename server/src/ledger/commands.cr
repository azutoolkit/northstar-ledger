require "../db/books"
require "./approvals"
require "./closing"
require "./reconciling"

module Northstar
  # Runs one command: once, whole, and remembered under its key.
  module Commands
    extend self

    # How the keys of automatic work start. People cannot use them, or they could take one and stop that work.
    AUTOMATIC = "auto-"

    # A repeat of the same request gets the answer the first one got. The same key on a different request is refused,
    # because one of the two would be lost without a word.
    def once(org_id : Int64, actor_id : String, key : String, command : JSON::Any, as type : T.class, & : Books -> T) : T forall T
      Books.change(org_id) do |books|
        if done = books.receipt(key)
          next T.from_json(done.outcome.to_json) if done.actor_id == actor_id && done.command == command
          Northstar.refuse("key_reused", "This key was already used for something else.")
        end
        outcome = yield books
        books.add_receipt(key, Receipt.new(actor_id: actor_id, command: command, outcome: JSON.parse(outcome.to_json)))
        outcome
      end
    end
  end
end
