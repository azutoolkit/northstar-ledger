require "./changing"

module Northstar
  # Calls off a payment that was not sent. Its bills can be paid again.
  class PaymentRuns::CancelService
    include CommandService
    include PaymentRuns::Changing

    def call(id : String, revision : Int32) : PaymentRuns::ChangeResponse
      run = run(id, revision)
      Northstar.refuse("wrong_state", "This was sent already.") if run.status.sent?
      Northstar.refuse("already_decided", "This was cancelled already.") if run.status.cancelled?
      dropped = run.items.map(&.copy_with(status: PaymentItemStatus::DROPPED))
      @books.forget_payment_file(run)
      finish("cancel_payments", run.copy_with(status: PaymentRunStatus::CANCELLED, items: dropped))
    end
  end
end
