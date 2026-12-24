require "./changing"

module Northstar
  # Takes back a payment that is not matched to the bank.
  class Invoices::ReversePaymentService
    include CommandService
    include Invoices::Changing

    def call(id : String, revision : Int32, payment_id : String) : Invoices::ChangeResponse
      invoice = issued(id, revision)
      payment = invoice.payments.find { |candidate| candidate.id == payment_id }
      Northstar.refuse("not_found", "This payment is not on the invoice.") unless payment
      Northstar.refuse("not_reversible", "This payment is matched to the bank. Undo the match first.") if payment.bank_line_id
      Northstar.refuse("not_reversible", "This payment is part of a payout, so it stays.") if payment.payout_id
      entry = reverse_entry(invoice, payment.entry_id)
      account = InvoiceAccount.new(invoice)
      account.take_back(payment)
      @books.take_back_payment(payment.id, entry)
      answer("reverse_payment", store(account.invoice), entry)
    end
  end
end
