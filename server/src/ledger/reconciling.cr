require "./invoicing"

module Northstar
  # Says what a line of the bank statement was, and takes that back.
  class Reconciling
    # The most a deposit may fall short and still be called a fee. Beyond it, something else is wrong.
    MAX_FEE_PERCENT = 10
    # More choices than any one bank line needs, and few enough that their sum stays a whole number of cents.
    MAX_CHOICES = 200

    def self.plausible_fee?(fee : Cents, gross : Cents) : Bool
      fee >= 0 && fee.to_i128 * 100 <= gross.to_i128 * MAX_FEE_PERCENT
    end

    private record Explained, entries : Array(JournalEntry), created : Array(CreatedPayment) = [] of CreatedPayment

    def initialize(@books : Books, @actor_id : String, @now : Time)
      @journal = JournalPoster.new(@books, @actor_id, @now)
      @invoicing = Invoicing.new(@books, @actor_id, @now)
    end

    def match(id : String, revision : Int32, how : BankMatch) : BankChanged
      line = line(id, revision)
      Northstar.refuse("already_decided", "This bank line is already matched.") if line.match
      explained = explain(line, how)
      made = MatchMade.new(
        how: how, by: @actor_id, at: @now, entry_ids: explained.entries.map(&.id), created_payments: explained.created,
      )
      finish("match_bank_line", line, made, explained.entries)
    end

    # Reverses what the match posted, last step first.
    def unmatch(id : String, revision : Int32) : BankChanged
      line = line(id, revision)
      made = line.match || Northstar.refuse("wrong_state", "This bank line is not matched.")
      entry = made.entry_ids.last?.try { |entry_id| @books.entry(entry_id) }
      Northstar.refuse("not_found", "The entry behind this match is missing.") unless entry
      entries = [@journal.reverse(entry, line.id)]
      @books.settle(@books.settled_by(line), nil)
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
      @invoicing.reverse_payment(id, revision, created.payment_id).entry
    end

    private def finish(did : String, line : BankLine, match : MatchMade?, entries : Array(JournalEntry)) : BankChanged
      changed = line.copy_with(match: match, revision: line.revision + 1)
      @books.save_bank_line(changed)
      BankChanged.new(did: did, line: changed, entries: entries)
    end

    private def line(id : String, revision : Int32) : BankLine
      line = @books.bank_line(id) || Northstar.refuse("not_found", "This bank line does not exist.")
      Northstar.refuse("stale", "This changed while you were looking. Review it again.") if line.revision != revision
      line
    end

    private def explain(line : BankLine, how : BankMatch) : Explained
      case how
      in ClearingMatch then Explained.new([settle(line, how.item_ids, how.accept_fee?)])
      in InvoicesMatch then pay_invoices(line, how.allocations)
      in BillsMatch    then pay_bills(line, how.allocations)
      in AccountMatch  then Explained.new([post_direct(line, how.account)])
      in BankMatch     then raise "Unknown match #{how.class}"
      end
    end

    private def settle(line : BankLine, item_ids : Array(String), accept_fee : Bool) : JournalEntry
      Northstar.refuse("invalid_input", "Choose what this pays.") if item_ids.empty?
      check_choices(item_ids, "The same payment is chosen twice.")
      items = @books.clearing_items(item_ids)
      Northstar.refuse("not_found", "One of these payments no longer exists.") if items.size != item_ids.size
      check_items(line, items, accept_fee)
      OwnersLimit.check(@books, @actor_id, accept_fee ? items.sum(&.amount) - line.size : 0_i64)
      entry = post(line, SourceType::SETTLEMENT, settlement_lines(line, items.sum(&.amount)))
      @books.settle(items, line)
      entry
    end

    private def check_choices(ids : Array(String), twice : String) : Nil
      Northstar.refuse("invalid_input", twice) if ids.uniq.size != ids.size
      Northstar.refuse("invalid_input", "Choose at most #{MAX_CHOICES}.") if ids.size > MAX_CHOICES
    end

    private def check_items(line : BankLine, items : Array(ClearingItem), accept_fee : Bool) : Nil
      Northstar.refuse("already_decided", "One of these is already matched.") if items.any?(&.bank_line_id)
      Northstar.refuse("invalid_input", "Money in cannot explain money out.") if items.any? { |item| item.inward != line.inward? }
      size = Money.format(line.size)
      missing = items.sum(&.net) - line.size
      return if missing == 0
      Northstar.refuse("unbalanced", "These come to #{Money.format(-missing)} less than #{size}.") if missing < 0
      Northstar.refuse("unbalanced", "These come to #{Money.format(missing)} more than #{size}.") unless line.inward?
      gross = items.sum(&.amount)
      unless Reconciling.plausible_fee?(gross - line.size, gross)
        Northstar.refuse("unbalanced", "#{Money.format(missing)} is missing. That is more than #{MAX_FEE_PERCENT}%, too much for a fee.")
      end
      return if accept_fee
      Northstar.refuse("unbalanced", "#{Money.format(missing)} is missing. Accept it as a fee, or choose something else.")
    end

    # Records a payment on each document, then settles them all with the one bank line.
    private def pay_invoices(line : BankLine, allocations : Array(Allocation)) : Explained
      Northstar.refuse("invalid_input", "Money going out does not pay an invoice.") unless line.inward?
      check_choices(allocations.map(&.invoice_id), "The same invoice is chosen twice.")
      check_amounts(line, allocations.map(&.amount))
      pay(line, allocations) do |allocation|
        invoice = @books.invoice(allocation.invoice_id) || Northstar.refuse("not_found", "One of these invoices does not exist.")
        paid = @invoicing.record_payment(invoice.id, invoice.revision, allocation.amount, booked_on(line))
        {paid.entry, CreatedPayment.new(invoice_id: invoice.id, payment_id: paid.invoice.payments.last.id)}
      end
    end

    private def pay_bills(line : BankLine, allocations : Array(BillAllocation)) : Explained
      Northstar.refuse("invalid_input", "Money coming in does not pay a bill.") if line.inward?
      check_choices(allocations.map(&.bill_id), "The same bill is chosen twice.")
      check_amounts(line, allocations.map(&.amount))
      pay(line, allocations) do |allocation|
        bill = @books.bill(allocation.bill_id) || Northstar.refuse("not_found", "One of these bills does not exist.")
        paid = Bills::RecordPaymentService.new(@books, @actor_id, @now).call(bill.id, bill.revision, allocation.amount, booked_on(line))
        {paid.entry, CreatedPayment.new(bill_id: bill.id, payment_id: paid.payment.id)}
      end
    end

    private def pay(line : BankLine, allocations : Array(T), & : T -> {JournalEntry?, CreatedPayment}) : Explained forall T
      entries = [] of JournalEntry
      created = allocations.map do |allocation|
        entry, payment = yield allocation
        entry.try { |posted| entries << posted }
        payment
      end
      entries << settle(line, created.map(&.payment_id), accept_fee: false)
      Explained.new(entries, created)
    end

    private def check_amounts(line : BankLine, amounts : Array(Cents)) : Nil
      # Few enough and small enough that their sum stays a whole number of cents.
      Northstar.refuse("invalid_input", "The amount must be above zero.") unless amounts.all?(&.in?(1..Money::MAX // MAX_CHOICES))
      left = line.size - amounts.sum(0_i64)
      Northstar.refuse("unbalanced", "#{Money.format(left)} is left to match.") if left > 0
      Northstar.refuse("unbalanced", "This is #{Money.format(-left)} more than the bank #{line.inward? ? "received" : "paid out"}.") if left < 0
    end

    private def post_direct(line : BankLine, account : String) : JournalEntry
      unless Chart.direct?(account)
        Northstar.refuse("invalid_input", "#{Chart.find(account).name} only changes through its own documents.")
      end
      OwnersLimit.check(@books, @actor_id, line.size)
      cash, other = JournalLine.debit("1010", line.size), JournalLine.credit(account, line.size)
      post(line, SourceType::BANK, line.inward? ? [cash, other] : [other.reversed, cash.reversed])
    end

    # Cash moves between clearing and the bank. What the processor or the bank kept is a fee.
    private def settlement_lines(line : BankLine, gross : Cents) : Array(JournalLine)
      return [JournalLine.debit("2020", gross), JournalLine.credit("1010", line.size)] unless line.inward?
      fee = gross - line.size
      lines = [JournalLine.debit("1010", line.size)]
      lines << JournalLine.debit("5030", fee) if fee > 0
      lines << JournalLine.credit("1030", gross)
    end

    # The line's own day, or today when that month is locked: otherwise a line that was open then, or whose match was undone
    # since, could never be explained.
    private def booked_on(line : BankLine) : Day
      @books.period_open?(line.on) ? line.on : Dates.of(@now)
    end

    private def post(line : BankLine, type : SourceType, lines : Array(JournalLine)) : JournalEntry
      @journal.post EntryDraft.new(
        posting_date: booked_on(line), source: Source.new(type: type, id: line.id), description: line.description, lines: lines,
        idempotency_key: "#{line.id}-r#{line.revision}",
      )
    end
  end
end
