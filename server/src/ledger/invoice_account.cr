require "azu/contract"

module Northstar
  # What one invoice is owed. Every way of changing that goes through here, so no path can take it below zero.
  class InvoiceAccount
    include Azu::Contract

    getter invoice : Invoice

    expects(:pay) { payment.amount > 0 && payment.amount <= invoice.due }
    ensures(:pay, old: invoice.due) { |left, before| left == before - payment.amount }
    expects(:credit) { note.amount > 0 && note.amount <= invoice.due }
    ensures(:credit, old: invoice.due) { |left, before| left == before - note.amount }
    expects(:take_back) { payment.bank_line_id.nil? && invoice.payments.includes?(payment) }
    ensures(:take_back, old: invoice.due) { |left, before| left == before + payment.amount }
    invariant { invoice.due >= 0 && invoice.due <= invoice.total }

    def initialize(@invoice : Invoice)
    end

    def pay(payment : InvoicePayment) : Cents
      change(payments: invoice.payments + [payment])
    end

    def credit(note : CreditNote) : Cents
      change(credits: invoice.credits + [note])
    end

    def take_back(payment : InvoicePayment) : Cents
      change(payments: invoice.payments.reject(payment))
    end

    private def change(**changes) : Cents
      @invoice = invoice.copy_with(**changes, revision: invoice.revision + 1)
      invoice.due
    end
  end
end
