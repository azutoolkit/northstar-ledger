require "./changing"
require "./returning"
require "./refunding"
require "../deposits/keeping"

module Northstar
  # Takes a match back.
  class BankLines::UnmatchService
    include CommandService
    include BankLines::Changing
    include BankLines::Returning
    include BankLines::Refunding
    include Deposits::Keeping

    # Reverses what the match posted, last step first.
    def call(id : String, revision : Int32) : BankLines::ChangeResponse
      line = line(id, revision)
      made = line.match || Northstar.refuse("wrong_state", "This bank line is not matched.")
      how = made.how
      return open_both(line, how.line_id) if how.is_a?(CancelMatch)
      payout = @books.payout_at(line)
      Northstar.refuse("wrong_state", "Undo the match of the payout after this one first.") if payout.try(&.passed_on)
      Northstar.refuse("wrong_state", "A payment on this line came back. Undo the match of its return first.") if @books.returned_since?(line)
      kept = @books.deposit_on(line)
      kept.try { |deposit| check_removable(deposit) }
      entry = made.entry_ids.last?.try { |entry_id| @books.entry(entry_id) }
      Northstar.refuse("not_found", "The entry behind this match is missing.") unless entry
      entries = [journal.reverse(entry, line.id)]
      payout ? @books.settle(payout, nil) : @books.settle(@books.settled_by(line), nil)
      @books.credits_refunded_by(line).each { |credit| owe_again(credit, line) }
      @books.take_back_refunds(line, entries.first)
      owe_deposits_again(entry, entries.first)
      kept.try { |deposit| remove(deposit) }
      @books.take_back_return(entry, entries.first)
      @books.payment_returned_by(line).try { |payment| send_again(payment) }
      made.created_payments.each do |created|
        take_back(created).try { |reversal| entries << reversal }
      end
      finish("unmatch_bank_line", line, nil, entries)
    end

    private def open_both(line : BankLine, other_id : String) : BankLines::ChangeResponse
      other = @books.bank_line(other_id)
      @books.save_bank_line(other.copy_with(match: nil, revision: other.revision + 1)) if other
      finish("unmatch_bank_line", line, nil, [] of JournalEntry)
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
