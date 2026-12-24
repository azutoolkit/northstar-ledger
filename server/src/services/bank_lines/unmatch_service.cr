require "./changing"

module Northstar
  # Takes a match back.
  class BankLines::UnmatchService
    include CommandService
    include BankLines::Changing

    # Reverses what the match posted, last step first.
    def call(id : String, revision : Int32) : BankLines::ChangeResponse
      line = line(id, revision)
      made = line.match || Northstar.refuse("wrong_state", "This bank line is not matched.")
      payout = @books.payout_at(line)
      Northstar.refuse("wrong_state", "Undo the match of the payout after this one first.") if payout.try(&.passed_on)
      entry = made.entry_ids.last?.try { |entry_id| @books.entry(entry_id) }
      Northstar.refuse("not_found", "The entry behind this match is missing.") unless entry
      entries = [journal.reverse(entry, line.id)]
      payout ? @books.settle(payout, nil) : @books.settle(@books.settled_by(line), nil)
      made.created_payments.each do |created|
        take_back(created).try { |reversal| entries << reversal }
      end
      finish("unmatch_bank_line", line, nil, entries)
    end

    private def take_back(created : CreatedPayment) : JournalEntry?
      if id = created.bill_id
        revision = @books.bill(id).try(&.revision) || 0
        return Bills::ReversePaymentService.new(@books, @actor_id, @now).call(id, revision, created.payment_id).entry
      end
      id = created.invoice_id || raise "A payment of nothing"
      revision = @books.invoice(id).try(&.revision) || 0
      Invoices::ReversePaymentService.new(@books, @actor_id, @now).call(id, revision, created.payment_id).entry
    end
  end
end
