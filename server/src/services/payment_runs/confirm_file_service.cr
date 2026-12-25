require "../bills/changing"
require "./changing"

module Northstar
  # Somebody brought the file to the bank, so its bills are paid.
  class PaymentRuns::ConfirmFileService
    include CommandService
    include Bills::Changing
    include PaymentRuns::Changing

    def call(id : String, revision : Int32, on : Day) : PaymentRuns::ChangeResponse
      run = run(id, revision)
      check(run, on)
      entries = [] of JournalEntry
      items = run.items.map do |item|
        bill = @books.bill(item.bill_id) || Northstar.refuse("not_found", "One of these bills does not exist.")
        paid = pay(bill, item.amount, on, id: "paid-#{run.id}-#{bill.id}", via: run.way)
        entries << paid.entry
        item.copy_with(status: PaymentItemStatus::PAID, payment_id: paid.payment.id)
      end
      @books.forget_payment_file(run)
      finish("confirm_file", run.copy_with(status: PaymentRunStatus::SENT, sent_on: on, items: items), entries)
    end

    private def check(run : PaymentRun, on : Day) : Nil
      Northstar.refuse("wrong_state", "There is no file for this payment.") unless run.way.file?
      released_at = run.released_at
      Northstar.refuse("wrong_state", "Only a released file can have been sent.") unless run.status.released? && released_at
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > Dates.of(@now)
      Northstar.refuse("invalid_input", "This is before the payment was released.") if on < Dates.of(released_at)
    end
  end
end
