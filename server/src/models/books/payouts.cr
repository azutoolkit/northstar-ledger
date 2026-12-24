module Northstar
  # What lies at the services that take payments, and what they paid out.
  class Books
    def payout(id : String) : Payout?
      rows(:payouts).where(id: id).first(as: Payout)
    end

    # Payouts on their way to the bank, or from it.
    def waiting_payouts : Array(Payout)
      ordered(:payouts).where(bank_line_id: nil, status: PayoutStatus::SENT.to_s).all(as: Payout)
    end

    def payout_at(line : BankLine) : Payout?
      rows(:payouts).where(bank_line_id: line.id).first(as: Payout)
    end

    # `outside_id` is what the service calls it.
    def add_payout(payout : Payout, outside_id : String) : Nil
      DATABASE.insert.into(:payouts).values(
        org_id: org_id, id: payout.id, service: payout.service, outside_id: outside_id, on_date: payout.on,
        amount_cents: payout.amount, left_cents: payout.left, passed_on: payout.passed_on, previous_id: payout.previous_id,
        status: payout.status.to_s, bank_line_id: payout.bank_line_id,
      ).commit
    end

    def payments_in(payout : Payout) : Array(InvoicePayment)
      ordered(:invoice_payments).where(payout_id: payout.id).all(as: InvoicePayment)
    end

    def movements_in(payout : Payout) : Array(Movement)
      ordered(:movements).where(payout_id: payout.id).all(as: Movement)
    end

    def movement(id : String) : Movement?
      rows(:movements).where(id: id).first(as: Movement)
    end

    def movements_on(invoice_id : String) : Array(Movement)
      ordered(:movements).where(invoice_id: invoice_id).all(as: Movement)
    end

    def add_movement(movement : Movement, outside_id : String) : Nil
      DATABASE.insert.into(:movements).values(
        org_id: org_id, id: movement.id, service: movement.service, outside_id: outside_id, kind: movement.kind.to_s,
        on_date: movement.on, amount_cents: movement.amount, fee_cents: movement.fee, invoice_id: movement.invoice_id,
        payout_id: movement.payout_id, bank_line_id: movement.bank_line_id, posted: json(movement.posted), revision: movement.revision,
      ).commit
    end

    def save_movement(movement : Movement) : Nil
      update(:movements, movement.id).set(posted: json(movement.posted), revision: movement.revision).commit
    end

    # Points a payout and all it contains at the bank line that settled it, or frees them again.
    def settle(payout : Payout, line : BankLine?) : Nil
      id = line.try(&.id)
      DATABASE.update.table(:payouts).set(bank_line_id: id).where(org_id: org_id, id: payout.id).commit
      {% for table in [:invoice_payments, :movements] %}
        DATABASE.update.table({{ table }}).set(bank_line_id: id).where(org_id: org_id, payout_id: payout.id).commit
      {% end %}
      payout.previous_id.try { |previous| update(:payouts, previous).set(passed_on: line ? true : nil).commit }
      touch_invoices rows(:invoice_payments).select(:invoice_id).where(payout_id: payout.id).all(as: String)
    end
  end
end
