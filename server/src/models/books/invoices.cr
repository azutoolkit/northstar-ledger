module Northstar
  # Invoices, with their payments and credit notes.
  class Books
    def invoice(id : String) : Invoice?
      return unless invoice = rows(:invoices).where(id: id).first(as: Invoice)
      invoice.copy_with(
        payments: ordered(:invoice_payments).where(invoice_id: id, reversal_id: nil).all(as: InvoicePayment),
        credits: ordered(:credit_notes).where(invoice_id: id).all(as: CreditNote),
      )
    end

    # Every invoice with something left to pay, the first due first.
    def open_invoices : Array(Invoice)
      open = ordered(:invoices).where(state: InvoiceState::ISSUED.to_s).where("paid_cents + credited_cents + COALESCE(deposited_cents, 0) < total_cents").all(as: Invoice)
      open.compact_map { |row| invoice(row.id) }.sort_by!(&.due_date)
    end

    def last_invoice_number : Int32?
      last = rows(:invoices).select(:number).where_not_null(:number).order(number: :desc).limit(1).first(as: Int32) || 0
      last = {last, DATABASE.query.from(:organizations).select(:invoices_before).where(id: org_id).first!(as: Int32)}.max
      last if last > 0
    end

    def add_invoice(invoice : Invoice) : Nil
      DATABASE.insert.into(:invoices).values(
        org_id: org_id, id: invoice.id, number: invoice.number, reference: invoice.reference, state: invoice.state.to_s,
        customer_id: invoice.customer_id, issue_date: invoice.issue_date, due_date: invoice.due_date,
        items: json(invoice.items), tax_bps: invoice.tax_bps, prepared_by: invoice.prepared_by, note: invoice.note,
        entry_id: invoice.entry_id, total_cents: invoice.total, paid_cents: invoice.paid,
        credited_cents: invoice.credited, deposited_cents: invoice.deposited, revision: invoice.revision,
      ).commit
    end

    def save_invoice(invoice : Invoice) : Nil
      update(:invoices, invoice.id).set(
        number: invoice.number, state: invoice.state.to_s, customer_id: invoice.customer_id,
        issue_date: invoice.issue_date, due_date: invoice.due_date, items: json(invoice.items),
        tax_bps: invoice.tax_bps, entry_id: invoice.entry_id, total_cents: invoice.total, paid_cents: invoice.paid,
        credited_cents: invoice.credited, deposited_cents: invoice.deposited, revision: invoice.revision,
      ).commit
    end

    # What whoever opens the draft should know. No customer sees it.
    def note_on_invoice(id : String, note : String) : Nil
      update(:invoices, id).set(note: note).commit
    end

    # `outside_id` is what the service that took it calls it.
    def add_payment(invoice_id : String, payment : InvoicePayment, outside_id : String? = nil) : Nil
      DATABASE.insert.into(:invoice_payments).values(
        org_id: org_id, id: payment.id, invoice_id: invoice_id, on_date: payment.on, amount_cents: payment.amount,
        entry_id: payment.entry_id, bank_line_id: payment.bank_line_id, service: payment.service, outside_id: outside_id,
        fee_cents: payment.fee, payout_id: payment.payout_id,
      ).commit
    end

    def take_back_payment(id : String, reversal : JournalEntry) : Nil
      update(:invoice_payments, id).set(reversal_id: reversal.id).commit
    end

    def invoice_mail(id : String) : InvoiceMail?
      rows(:invoice_mails).where(id: id).first(as: InvoiceMail)
    end

    def invoice_mails(invoice_id : String) : Array(InvoiceMail)
      rows(:invoice_mails).where(invoice_id: invoice_id).order(position: :desc).all(as: InvoiceMail)
    end

    def add_credit_note(invoice_id : String, note : CreditNote) : Nil
      DATABASE.insert.into(:credit_notes).values(
        org_id: org_id, id: note.id, invoice_id: invoice_id, on_date: note.on, amount_cents: note.amount,
        reason: note.reason, entry_id: note.entry_id,
      ).commit
    end
  end
end
