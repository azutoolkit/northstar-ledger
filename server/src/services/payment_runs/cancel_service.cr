require "./changing"

module Northstar
  # Calls off what was not sent of a payment. Its bills can be paid again.
  class PaymentRuns::CancelService
    include CommandService
    include PaymentRuns::Changing

    def call(id : String, revision : Int32) : PaymentRuns::ChangeResponse
      run = run(id, revision)
      Northstar.refuse("wrong_state", "This was sent already.") if run.status.sent?
      Northstar.refuse("already_decided", "This was cancelled already.") if run.status.cancelled?
      Northstar.refuse("wrong_state", "Plaid is being asked to send some of this. Look again in a few minutes.") if @books.asking_plaid?(run)
      items = run.items.map { |item| item.open? ? item.copy_with(status: PaymentItemStatus::DROPPED) : item }
      @books.forget_payment_file(run)
      finish("cancel_payments", over(run.copy_with(items: items)))
    end
  end
end
