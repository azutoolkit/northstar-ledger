require "./changing"

module Northstar
  # Ends it for good. What it billed stays.
  class RepeatingInvoices::StopService
    include CommandService
    include RepeatingInvoices::Changing

    def call(id : String, revision : Int32) : RepeatingInvoices::ChangeResponse
      store("stop_repeating", current(id, revision).copy_with(next_on: nil, paused: false, stopped: true, revision: revision + 1))
    end
  end
end
