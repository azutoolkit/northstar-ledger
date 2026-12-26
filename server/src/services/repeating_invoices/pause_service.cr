require "./changing"

module Northstar
  # Bills nothing until somebody resumes it.
  class RepeatingInvoices::PauseService
    include CommandService
    include RepeatingInvoices::Changing

    def call(id : String, revision : Int32) : RepeatingInvoices::ChangeResponse
      repeating = current(id, revision)
      Northstar.refuse("wrong_state", "This repeating invoice is not active.") unless repeating.next_on
      store("pause_repeating", repeating.copy_with(next_on: nil, paused: true, revision: revision + 1))
    end
  end
end
