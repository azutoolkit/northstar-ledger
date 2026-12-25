require "./changing"

module Northstar
  # Sends refused entries again: one, or all.
  class Exports::RetryService
    include CommandService
    include Exports::Changing

    def call(entry_id : String?) : Exports::ChangeResponse
      found = export
      again = @books.ask_again(found, entry_id)
      Northstar.refuse("wrong_state", "This was tried again already.") if again == 0
      Outbox.hurry(@books.org_id, EntryExport::KIND)
      Exports::ChangeResponse.new(revision: found.revision)
    end
  end
end
