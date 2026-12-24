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

    def payout_called(service : String, outside_id : String) : Payout?
      rows(:payouts).where(service: service, outside_id: outside_id).first(as: Payout)
    end

    # What a service calls the payouts that are known.
    def payouts_known(service : String) : Set(String)
      rows(:payouts).select(:outside_id).where(service: service).all(as: String).to_set
    end

    # The last payout that left something behind which no other has taken along yet.
    def payout_with_rest(service : String) : Payout?
      sent = rows(:payouts).where(service: service, status: PayoutStatus::SENT.to_s).order(position: :desc).limit(1).first(as: Payout)
      sent if sent && sent.left != 0
    end

    # What was in a payout that came back, and waits to be sent again.
    def payouts_returned(service : String) : Array(Payout)
      ordered(:payouts).where(service: service, status: PayoutStatus::FAILED.to_s).all(as: Payout).select do |payout|
        payments_in(payout).present? || movements_in(payout).present?
      end
    end

    def fail_payout(payout : Payout) : Nil
      update(:payouts, payout.id).set(status: PayoutStatus::FAILED.to_s, previous_id: nil).commit
    end

    # The one that took along what this one left.
    def payout_after(payout : Payout) : Payout?
      rows(:payouts).where(previous_id: payout.id).first(as: Payout)
    end

    def save_rest(payout : Payout) : Nil
      update(:payouts, payout.id).set(left_cents: payout.left, previous_id: payout.previous_id).commit
    end

    # The day of the last payout that is known.
    def last_payout_on(service : String) : Day?
      rows(:payouts).select(:on_date).where(service: service).order(on_date: :desc).limit(1).first(as: Time)
    end

    # The invoice a payment at a service was for, also when the payment was taken back here since.
    def invoice_paid_by(service : String, payment_id : String) : String?
      rows(:invoice_payments).select(:invoice_id).where(service: service, outside_id: payment_id).first(as: String) ||
        movement_called(service, payment_id).try(&.invoice_id)
    end

    # Whether the books have heard of a payment at a service.
    def payment_known?(service : String, payment_id : String) : Bool
      !invoice_paid_by(service, payment_id).nil? || !movement_called(service, payment_id).nil?
    end

    # A payment that counts and is in no payout yet.
    def payment_waiting(service : String, payment_id : String) : InvoicePayment?
      rows(:invoice_payments).where(service: service, outside_id: payment_id, reversal_id: nil, payout_id: nil).first(as: InvoicePayment)
    end

    # What the service calls payments whose fee it has not told yet.
    def payments_without_fee(service : String) : Array(String)
      rows(:invoice_payments).select(:outside_id).where(service: service, fee_cents: nil, reversal_id: nil).order(position: :asc).all(as: String)
    end

    def save_fee(payment : InvoicePayment, fee : Cents) : Nil
      update(:invoice_payments, payment.id).set(fee_cents: fee).commit
      touch_invoices rows(:invoice_payments).select(:invoice_id).where(id: payment.id).all(as: String)
    end

    def put_in(payout : Payout, payment : InvoicePayment, fee : Cents) : Nil
      update(:invoice_payments, payment.id).set(payout_id: payout.id, fee_cents: fee).commit
      touch_invoices rows(:invoice_payments).select(:invoice_id).where(id: payment.id).all(as: String)
    end

    def put_in(payout : Payout, movement : Movement, fee : Cents) : Nil
      update(:movements, movement.id).set(payout_id: payout.id, fee_cents: fee, revision: movement.revision + 1).commit
    end

    def movement_called(service : String, outside_id : String) : Movement?
      rows(:movements).where(service: service, outside_id: outside_id).first(as: Movement)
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
