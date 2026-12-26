module Northstar
  value Invoice, id : String, number : Int32?, state : InvoiceState, customer_id : String, issue_date : Day,
    due_date : Day, items : Array(InvoiceItem), tax_bps : Int32, prepared_by : String, note : String?,
    payments : Array(InvoicePayment) = [] of Northstar::InvoicePayment, credits : Array(CreditNote) = [] of Northstar::CreditNote,
    entry_id : String?, revision : Int32, reference : String? = nil, deposited : Cents? = nil,
    repeating_id : String? = nil, repeated_on : Day? = nil do
    # What it is called. One that came with the opening balances keeps the number it had, as `reference`.
    def called : String
      reference || number.to_s
    end

    def subtotal : Cents
      items.sum(&.total)
    end

    def tax : Cents
      Money.share(subtotal, tax_bps, 10_000)
    end

    def total : Cents
      subtotal + tax
    end

    def paid : Cents
      payments.sum(0_i64, &.amount)
    end

    def credited : Cents
      credits.sum(0_i64, &.amount)
    end

    # What deposits of the customer cover. Missing for none.
    def covered : Cents
      deposited || 0_i64
    end

    # Tax is worked out on everything returned so far, so several returns together give back exactly the tax charged.
    def return_lines(before : Cents, amount : Cents, from account : String) : Array(JournalLine)
      returned = Money.share(before + amount, tax, total) - Money.share(before, tax, total)
      lines = [JournalLine.debit("4020", amount - returned), JournalLine.debit("2100", returned), JournalLine.credit(account, amount)]
      lines.reject { |line| line.debit == 0 && line.credit == 0 }
    end

    def due : Cents
      state.issued? ? total - paid - covered - credited : 0_i64
    end

    def overdue?(today : Day) : Bool
      due > 0 && due_date < today
    end
  end
end
