require "./changing"

module Northstar
  # Records a customer's payment. One made online brings what its service says about it.
  class Invoices::RecordPaymentService
    include CommandService
    include Invoices::Changing

    def call(id : String, revision : Int32, amount : Cents, on : Day, online : OnlinePayment? = nil) : Invoices::ChangeResponse
      invoice = issued(id, revision)
      check_amount(invoice, amount)
      Northstar.refuse("invalid_input", "A payment cannot be dated in the future.") if on > today
      Northstar.refuse("invalid_input", "The payment is dated before the invoice.") if on < invoice.issue_date
      payment_id = "payment:#{invoice.id}:#{invoice.revision}"
      lines = [JournalLine.debit("1030", amount), JournalLine.credit("1020", amount)]
      entry = post(invoice, SourceType::CUSTOMER_PAYMENT, on, "Payment from #{label(invoice)}", payment_id, lines)
      payment = InvoicePayment.new(id: payment_id, on: on, amount: amount, entry_id: entry.id, bank_line_id: nil, service: online.try(&.service), fee: online.try(&.fee))
      account = InvoiceAccount.new(invoice)
      account.pay(payment)
      @books.add_payment(invoice.id, payment, outside_id: online.try(&.outside_id))
      answer("record_payment", store(account.invoice), entry)
    end
  end
end
