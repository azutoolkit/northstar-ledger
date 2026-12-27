module Northstar
  # Money on its way to or from the bank.
  class Books
    def add_card_batch(batch : CardBatch) : Nil
      Records::CardBatch.add(
        org_id, id: batch.id, on_date: batch.on, amount_cents: batch.amount, fee_cents: batch.fee,
        entry_id: batch.entry_id, bank_line_id: batch.bank_line_id,
      )
    end

    def add_sweep(sweep : Sweep) : Nil
      Records::Sweep.add(
        org_id, id: sweep.id, on_date: sweep.on, amount_cents: sweep.amount, entry_id: sweep.entry_id, bank_line_id: sweep.bank_line_id,
        failed_on: sweep.failed_on,
      )
    end

    # Payments and card sales on their way to or from the bank, by their ids.
    def clearing_items(ids : Array(String)) : Array(ClearingItem)
      clearing_items_where(id: ids)
    end

    def settled_by(line : BankLine) : Array(ClearingItem)
      clearing_items_where(bank_line_id: line.id)
    end

    # What a bank line may settle by itself. What lies at a service is not in it: that comes with a payout.
    def waiting_items : Array(ClearingItem)
      clearing_items_where(bank_line_id: nil).reject(&.service)
    end

    private def clearing_items_where(**condition) : Array(ClearingItem)
      payments = Records::InvoicePayment.of(org_id).order(position: :asc).where(**condition).where(reversal_id: nil).all(as: InvoicePayment)
      batches = Records::CardBatch.of(org_id).order(position: :asc).where(**condition).all(as: CardBatch)
      # Plaid pays from what lies there, so the bank never shows those.
      bills = Records::BillPayment.of(org_id).order(position: :asc).where(**condition).where(reversal_id: nil).where("via IS DISTINCT FROM 'PLAID'").all(as: BillPayment)
      sweeps = Records::Sweep.of(org_id).order(position: :asc).where(**condition).where(failed_on: nil).all(as: Sweep)
      payments.map { |item| ClearingItem.new(item.id, true, item.amount, item.fee || 0_i64, item.bank_line_id, item.service) } +
        batches.map { |item| ClearingItem.new(item.id, true, item.amount, item.fee, item.bank_line_id) } +
        bills.map { |item| ClearingItem.new(item.id, false, item.amount, 0_i64, item.bank_line_id) } +
        sweeps.map { |item| ClearingItem.new(item.id, item.amount < 0, item.amount.abs, 0_i64, item.bank_line_id, mark: item.mark) }
    end

    # Points clearing items at the bank line that settled them, or frees them again. An invoice whose payment moved
    # has changed, so its revision goes up.
    def settle(items : Array(ClearingItem), line : BankLine?) : Nil
      ids = items.map(&.id)
      return if ids.empty?
      {% for record in %w[InvoicePayment CardBatch BillPayment Sweep] %}
        Records::{{ record.id }}.change(org_id).set(bank_line_id: line.try(&.id)).where(id: ids).commit
      {% end %}
      touch_invoices Records::InvoicePayment.of(org_id).query.select(:invoice_id).where(id: ids).all(as: String)
    end

    private def touch_invoices(ids : Array(String)) : Nil
      invoices = Assembler.invoices(org_id, ids.uniq)
      raise "An invoice of #{ids.join(", ")} is missing" if invoices.size < ids.uniq.size
      # Saved whole, so what it says is paid is added up again from its payments.
      invoices.each { |invoice| save_invoice(invoice.copy_with(revision: invoice.revision + 1)) }
    end
  end
end
