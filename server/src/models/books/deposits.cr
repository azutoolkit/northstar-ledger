module Northstar
  # What customers paid ahead.
  class Books
    def deposit(id : String) : Deposit?
      return unless deposit = Records::Deposit.of(org_id).where(id: id).first(as: Deposit)
      deposit.copy_with(
        uses: Records::DepositUse.of(org_id).order(position: :asc).where(deposit_id: id, reversal_id: nil).all(as: DepositUseRow).map(&.use),
        refunds: Records::DepositRefund.of(org_id).order(position: :asc).where(deposit_id: id, reversal_id: nil).all(as: DepositRefundRow).map(&.refund),
      )
    end

    # What this line brought that no invoice asked for.
    def deposit_on(line : BankLine) : Deposit?
      Records::Deposit.of(org_id).query.select(:id).where(line_id: line.id, voided: false).first(as: String).try { |id| deposit(id) }
    end

    # The deposits this entry paid back.
    def deposits_paid_back_by(entry : JournalEntry) : Array(Deposit)
      ids = Records::DepositRefund.of(org_id).query.select(:deposit_id).where(entry_id: entry.id, reversal_id: nil).all(as: String)
      Assembler.deposits(org_id, ids)
    end

    def add_deposit(deposit : Deposit) : Nil
      Records::Deposit.add(
        org_id, id: deposit.id, customer_id: deposit.customer_id, on_date: deposit.on, came_on: deposit.came_on, owed_on: deposit.owed_on, amount_cents: deposit.amount, settled_cents: deposit.settled,
        line_id: deposit.line_id, movement_id: deposit.movement_id, entry_id: deposit.entry_id, voided: deposit.voided, revision: deposit.revision,
      )
    end

    # Only what was used or paid back ever changes, and whether the deposit still counts.
    def save_deposit(deposit : Deposit) : Nil
      Records::Deposit.change(org_id).where(id: deposit.id).set(settled_cents: deposit.settled, owed_on: deposit.owed_on, voided: deposit.voided, revision: deposit.revision).commit
    end

    def add_deposit_use(deposit_id : String, use : DepositUse) : Nil
      Records::DepositUse.add(org_id, id: use.id, deposit_id: deposit_id, invoice_id: use.invoice_id, on_date: use.on, amount_cents: use.amount, entry_id: use.entry_id)
    end

    def take_back_deposit_use(id : String, reversal : JournalEntry) : Nil
      Records::DepositUse.change(org_id).where(id: id).set(reversal_id: reversal.id).commit
    end

    def add_deposit_refund(deposit_id : String, refund : DepositRefund) : Nil
      Records::DepositRefund.add(
        org_id, id: refund.id, deposit_id: deposit_id, on_date: refund.on, amount_cents: refund.amount, line_id: refund.line_id,
        movement_id: refund.movement_id, entry_id: refund.entry_id,
      )
    end

    def take_back_deposit_refunds(entry : JournalEntry, reversal : JournalEntry) : Nil
      Records::DepositRefund.change(org_id).set(reversal_id: reversal.id).where(entry_id: entry.id, reversal_id: nil).commit
    end
  end
end
