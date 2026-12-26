require "./changing"

module Northstar
  # What passed while it was paused is not billed any more.
  class RepeatingInvoices::ResumeService
    include CommandService
    include RepeatingInvoices::Changing

    def call(id : String, revision : Int32) : RepeatingInvoices::ChangeResponse
      repeating = current(id, revision)
      Northstar.refuse("wrong_state", "This repeating invoice is not paused.") unless repeating.paused
      sends_to = check_sending(repeating.customer_id, repeating.items, repeating.tax_bps) if repeating.sends
      store("resume_repeating", repeating.copy_with(sends_to: sends_to, next_on: repeating.next_day(open_from(repeating.billed_on)), paused: false, revision: revision + 1))
    end
  end
end
