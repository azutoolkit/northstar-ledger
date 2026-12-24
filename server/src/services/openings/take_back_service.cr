require "./standing"

module Northstar
  # Undoes all of it on its own day, as if it had never been.
  class Openings::TakeBackService
    include CommandService
    include Openings::Standing

    def call : OpeningState
      entry = @books.opening || refuse("There are no opening balances to take back.", "not_found")
      reason = kept(entry)
      refuse(reason, "wrong_state") if reason
      journal.reverse(entry, entry.source.id, on: entry.posting_date)
      @books.invoices_of(entry).each do |invoice|
        void = invoice.copy_with(state: InvoiceState::VOID, revision: invoice.revision + 1)
        @books.save_invoice(void)
        CheckoutWatching.look_again(@books, void)
      end
      @books.bills_of(entry).each { |bill| @books.void_bill(bill) }
      @books.bring_forward(0_i64, 0)
      state
    end
  end
end
