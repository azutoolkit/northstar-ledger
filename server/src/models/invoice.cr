module Northstar
  value Invoice, id : String, number : Int32?, state : InvoiceState, customer_id : String, issue_date : Day,
    due_date : Day, items : Array(InvoiceItem), tax_bps : Int32, prepared_by : String, note : String?,
    payments : Array(InvoicePayment) = [] of Northstar::InvoicePayment, credits : Array(CreditNote) = [] of Northstar::CreditNote,
    entry_id : String?, revision : Int32, reference : String? = nil do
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

    def due : Cents
      state.issued? ? total - paid - credited : 0_i64
    end

    def overdue?(today : Day) : Bool
      due > 0 && due_date < today
    end
  end
end
