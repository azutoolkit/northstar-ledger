module Northstar
  # Money on its way to or from the bank.
  class Books
    def add_card_batch(batch : CardBatch) : Nil
      DATABASE.insert.into(:card_batches).values(
        org_id: org_id, id: batch.id, on_date: batch.on, amount_cents: batch.amount, fee_cents: batch.fee,
        entry_id: batch.entry_id, bank_line_id: batch.bank_line_id,
      ).commit
    end

    def add_sweep(sweep : Sweep) : Nil
      DATABASE.insert.into(:sweeps).values(
        org_id: org_id, id: sweep.id, on_date: sweep.on, amount_cents: sweep.amount, entry_id: sweep.entry_id, bank_line_id: sweep.bank_line_id,
        failed_on: sweep.failed_on,
      ).commit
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
      payments = ordered(:invoice_payments).where(**condition).where(reversal_id: nil).all(as: InvoicePayment)
      batches = ordered(:card_batches).where(**condition).all(as: CardBatch)
      # Plaid pays from what lies there, so the bank never shows those.
      bills = ordered(:bill_payments).where(**condition).where(reversal_id: nil).where("via IS DISTINCT FROM 'PLAID'").all(as: BillPayment)
      sweeps = ordered(:sweeps).where(**condition).where(failed_on: nil).all(as: Sweep)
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
      {% for table in [:invoice_payments, :card_batches, :bill_payments, :sweeps] %}
        DATABASE.update.table({{ table }}).set(bank_line_id: line.try(&.id)).where(org_id: org_id, id: ids).commit
      {% end %}
      touch_invoices rows(:invoice_payments).select(:invoice_id).where(id: ids).all(as: String)
    end

    private def touch_invoices(ids : Array(String)) : Nil
      ids.uniq.each do |id|
        current = invoice(id) || raise "Invoice #{id} is missing"
        save_invoice(current.copy_with(revision: current.revision + 1))
      end
    end
  end
end
