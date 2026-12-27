module Northstar
  # What lies at the services that take payments, and what they paid out.
  class Books
    def payout(id : String) : Payout?
      Records::Payout.of(org_id).where(id: id).first(as: Payout)
    end

    # Payouts on their way to the bank, or from it.
    def waiting_payouts : Array(Payout)
      Records::Payout.of(org_id).order(position: :asc).where(bank_line_id: nil, status: PayoutStatus::SENT.to_s).all(as: Payout)
    end

    def payout_at(line : BankLine) : Payout?
      Records::Payout.of(org_id).where(bank_line_id: line.id).first(as: Payout)
    end

    # `outside_id` is what the service calls it, and `account_id` whose balance it came from.
    def add_payout(payout : Payout, outside_id : String, account_id : String) : Nil
      Records::Payout.add(
        org_id, id: payout.id, service: payout.service, account_id: account_id, outside_id: outside_id, on_date: payout.on,
        amount_cents: payout.amount, left_cents: payout.left, passed_on: payout.passed_on, previous_id: payout.previous_id,
        status: payout.status.to_s, bank_line_id: payout.bank_line_id,
      )
    end

    def payout_called(service : String, outside_id : String) : Payout?
      Records::Payout.of(org_id).where(service: service, outside_id: outside_id).first(as: Payout)
    end

    # What a service calls the payouts of an account that are known.
    def payouts_known(service : String, account_id : String) : Set(String)
      Records::Payout.of(org_id).query.select(:outside_id).where(service: service, account_id: account_id).all(as: String).to_set
    end

    # What it left is part of the next one.
    def last_payout(service : String, account_id : String) : Payout?
      Records::Payout.of(org_id).where(service: service, account_id: account_id, status: PayoutStatus::SENT.to_s).order(position: :desc).limit(1).first(as: Payout)
    end

    # What was in a payout that came back, and waits to be sent again.
    def payouts_returned(service : String, account_id : String) : Array(Payout)
      failed = Records::Payout.of(org_id).order(position: :asc).where(service: service, account_id: account_id, status: PayoutStatus::FAILED.to_s).all(as: Payout)
      return failed if failed.empty?
      ids = failed.map(&.id)
      filled = Records::InvoicePayment.among(org_id, ids, :payout_id).query.select(:payout_id).all(as: String).to_set
      filled.concat Records::Movement.among(org_id, ids, :payout_id).query.select(:payout_id).all(as: String)
      failed.select(&.id.in?(filled))
    end

    def fail_payout(payout : Payout) : Nil
      Records::Payout.change(org_id).where(id: payout.id).set(status: PayoutStatus::FAILED.to_s, previous_id: nil).commit
    end

    # The one that took along what this one left.
    def payout_after(payout : Payout) : Payout?
      Records::Payout.of(org_id).where(previous_id: payout.id).first(as: Payout)
    end

    def save_rest(payout : Payout) : Nil
      Records::Payout.change(org_id).where(id: payout.id).set(left_cents: payout.left, previous_id: payout.previous_id).commit
    end

    # The day of the last payout that is known.
    def last_payout_on(service : String, account_id : String) : Day?
      Records::Payout.of(org_id).query.select(:on_date).where(service: service, account_id: account_id).order(on_date: :desc).limit(1).first(as: Time)
    end

    # The invoice a payment at a service was for, also when the payment was taken back here since.
    def invoice_paid_by(service : String, payment_id : String) : String?
      Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(service: service, outside_id: payment_id).first(as: String) ||
        movement_called(service, payment_id).try(&.invoice_id)
    end

    # The invoice a payment at a service still counts for.
    def invoice_settled_by(service : String, payment_id : String) : String?
      Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(service: service, outside_id: payment_id, reversal_id: nil).first(as: String)
    end

    # Whether the books have heard of a payment at a service.
    def payment_known?(service : String, payment_id : String) : Bool
      !invoice_paid_by(service, payment_id).nil? || !movement_called(service, payment_id).nil?
    end

    # A payment that counts and is in no payout yet.
    def payment_waiting(service : String, payment_id : String) : InvoicePayment?
      Records::InvoicePayment.of(org_id).where(service: service, outside_id: payment_id, reversal_id: nil, payout_id: nil).first(as: InvoicePayment)
    end

    # What the service calls payments whose fee it has not told yet.
    def payments_without_fee(service : String) : Array(String)
      Records::InvoicePayment.of(org_id).query.select(:outside_id).where(service: service, fee_cents: nil, reversal_id: nil).order(position: :asc).all(as: String)
    end

    def save_fee(payment : InvoicePayment, fee : Cents) : Nil
      Records::InvoicePayment.change(org_id).where(id: payment.id).set(fee_cents: fee).commit
      touch_invoices Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(id: payment.id).all(as: String)
    end

    def put_in(payout : Payout, payment : InvoicePayment, fee : Cents) : Nil
      Records::InvoicePayment.change(org_id).where(id: payment.id).set(payout_id: payout.id, fee_cents: fee).commit
      touch_invoices Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(id: payment.id).all(as: String)
    end

    def put_in(payout : Payout, movement : Movement, fee : Cents) : Nil
      Records::Movement.change(org_id).where(id: movement.id).set(payout_id: payout.id, fee_cents: fee, revision: movement.revision + 1).commit
    end

    def movement_called(service : String, outside_id : String) : Movement?
      Records::Movement.of(org_id).where(service: service, outside_id: outside_id).first(as: Movement)
    end

    def payments_in(payout : Payout) : Array(InvoicePayment)
      Records::InvoicePayment.of(org_id).order(position: :asc).where(payout_id: payout.id).all(as: InvoicePayment)
    end

    def movements_in(payout : Payout) : Array(Movement)
      Records::Movement.of(org_id).order(position: :asc).where(payout_id: payout.id).all(as: Movement)
    end

    def movement(id : String) : Movement?
      Records::Movement.of(org_id).where(id: id).first(as: Movement)
    end

    def movements_on(invoice_id : String) : Array(Movement)
      Records::Movement.of(org_id).order(position: :asc).where(invoice_id: invoice_id).all(as: Movement)
    end

    def add_movement(movement : Movement, outside_id : String) : Nil
      Records::Movement.add(
        org_id, id: movement.id, service: movement.service, outside_id: outside_id, kind: movement.kind.to_s,
        on_date: movement.on, amount_cents: movement.amount, fee_cents: movement.fee, invoice_id: movement.invoice_id,
        deposit_id: movement.deposit_id, request_id: movement.request_id, payment_id: movement.payment_id, payout_id: movement.payout_id, bank_line_id: movement.bank_line_id, posted: json(movement.posted), revision: movement.revision,
      )
    end

    # What gives this money back, now gives this deposit back, or none.
    def give_back(payment : Movement, deposit_id : String?) : Nil
      Records::Movement.change(org_id).set(deposit_id: deposit_id).where(payment_id: payment.id).commit
    end

    def save_movement(movement : Movement) : Nil
      Records::Movement.change(org_id).where(id: movement.id).set(posted: json(movement.posted), deposit_id: movement.deposit_id, request_id: movement.request_id, revision: movement.revision).commit
    end

    # Points a payout and all it contains at the bank line that settled it, or frees them again.
    def settle(payout : Payout, line : BankLine?) : Nil
      id = line.try(&.id)
      Records::Payout.change(org_id).set(bank_line_id: id).where(id: payout.id).commit
      {% for record in %w[InvoicePayment Movement] %}
        Records::{{ record.id }}.change(org_id).set(bank_line_id: id).where(payout_id: payout.id).commit
      {% end %}
      payout.previous_id.try { |previous| Records::Payout.change(org_id).where(id: previous).set(passed_on: line ? true : nil).commit }
      touch_invoices Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(payout_id: payout.id).all(as: String)
    end
  end
end
