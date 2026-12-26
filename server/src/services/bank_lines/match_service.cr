require "./changing"
require "./returning"
require "./refunding"
require "../deposits/keeping"

module Northstar
  # Says what a line of the bank statement was.
  class BankLines::MatchService
    include CommandService
    include BankLines::Changing
    include BankLines::Returning
    include BankLines::Refunding
    include Deposits::Keeping

    # The most a deposit may fall short and still be called a fee. Beyond it, something else is wrong.
    MAX_FEE_PERCENT = 10
    # More choices than any one bank line needs, and few enough that their sum stays a whole number of cents.
    MAX_CHOICES = 200

    def self.plausible_fee?(fee : Cents, gross : Cents) : Bool
      fee >= 0 && fee.to_i128 * 100 <= gross.to_i128 * MAX_FEE_PERCENT
    end

    private record Explained, entries : Array(JournalEntry), created : Array(CreatedPayment) = [] of CreatedPayment

    def call(id : String, revision : Int32, how : BankMatch) : BankLines::ChangeResponse
      line = line(id, revision)
      Northstar.refuse("already_decided", "This bank line is already matched.") if line.match
      explained = explain(line, how)
      made = MatchMade.new(
        how: how, by: @actor_id, at: @now, entry_ids: explained.entries.map(&.id), created_payments: explained.created,
      )
      finish("match_bank_line", line, made, explained.entries)
    end

    private def explain(line : BankLine, how : BankMatch) : Explained
      case how
      in ClearingMatch then Explained.new([settle(line, how.item_ids, how.accept_fee?)])
      in InvoicesMatch then pay_invoices(line, how.allocations, how.deposit)
      in BillsMatch    then pay_bills(line, how.allocations)
      in PayoutMatch   then Explained.new([settle_payout(line, how.payout_id)])
      in ReturnedMatch then Explained.new([bring_back(line, how.payment_id)])
      in RefundedMatch then Explained.new([take_refund(line, how.allocations)])
      in PaidBackMatch then Explained.new([pay_deposits_back(line, how.allocations)])
      in AccountMatch  then Explained.new([post_direct(line, how.account)])
      in CancelMatch   then cancel(line, how.line_id)
      in BankMatch     then raise "Unknown match #{how.class}"
      end
    end

    # The bank took one of these back, so together they are nothing.
    private def cancel(line : BankLine, other_id : String) : Explained
      other = @books.bank_line(other_id) || Northstar.refuse("not_found", "The other bank line does not exist.")
      check_opposite(line, other)
      Northstar.refuse("wrong_state", "Undo the match of the other line first.") if other.match
      made = MatchMade.new(how: CancelMatch.new(line.id), by: @actor_id, at: @now, entry_ids: [] of String, created_payments: [] of CreatedPayment)
      @books.save_bank_line(other.copy_with(match: made, revision: other.revision + 1))
      Explained.new([] of JournalEntry)
    end

    # Where only a person says that these belong together, this hides as much money as any other line put aside without a document.
    private def check_opposite(line : BankLine, other : BankLine) : Nil
      known = @books.counterpart_of(line)
      return if known.try(&.id) == other.id
      unless known.nil? && @books.counterpart_of(other).nil? && line.amount + other.amount == 0
        Northstar.refuse("invalid_input", "Only a line and the one that takes it back cancel each other out.")
      end
      OwnersLimit.check(@books, @actor_id, line.size)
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

    # One line of the bank for everything in a payout. The fees are known, so nobody has to accept them.
    private def settle_payout(line : BankLine, payout_id : String) : JournalEntry
      payout = @books.payout(payout_id) || Northstar.refuse("not_found", "This payout does not exist.")
      movements = @books.movements_in(payout)
      check_payout(line, payout, movements)
      fees = @books.payments_in(payout).sum(0_i64) { |payment| payment.fee || 0_i64 } + movements.sum(0_i64, &.fee)
      entry = post(line, SourceType::SETTLEMENT, payout_lines(payout.amount, fees))
      @books.settle(payout, line)
      entry
    end

    private def check_payout(line : BankLine, payout : Payout, movements : Array(Movement)) : Nil
      Northstar.refuse("already_decided", "This payout is already matched.") if payout.bank_line_id
      Northstar.refuse("wrong_state", "#{PaymentService::NAMES[payout.service]} could not send this payout.") if payout.status.failed?
      previous = payout.previous_id.try { |id| @books.payout(id) }
      Northstar.refuse("wrong_state", "Match the payout before this one first.") if previous && previous.bank_line_id.nil?
      Northstar.refuse("wrong_state", "Say first what the unexplained money in this payout is.") if movements.any?(&.undecided?)
      return if payout.amount == line.amount
      Northstar.refuse("unbalanced", "This payout is #{Money.format(payout.amount)}, and the bank shows #{Money.format(line.amount)}.")
    end

    # The money reaches the bank, the fees are known, and AR Clearing is rid of both. A payout below zero does the opposite.
    private def payout_lines(amount : Cents, fees : Cents) : Array(JournalLine)
      { {"1010", amount}, {"5030", fees}, {"1030", -(amount + fees)} }.to_a.reject(&.last.zero?).map do |account, debit|
        debit > 0 ? JournalLine.debit(account, debit) : JournalLine.credit(account, -debit)
      end
    end

    private def check_choices(ids : Array(String), twice : String) : Nil
      Northstar.refuse("invalid_input", twice) if ids.uniq.size != ids.size
      Northstar.refuse("invalid_input", "Choose at most #{MAX_CHOICES}.") if ids.size > MAX_CHOICES
    end

    private def check_items(line : BankLine, items : Array(ClearingItem), accept_fee : Bool) : Nil
      Northstar.refuse("already_decided", "One of these is already matched.") if items.any?(&.bank_line_id)
      Northstar.refuse("invalid_input", "Money in cannot explain money out.") if items.any? { |item| item.inward != line.inward? }
      Northstar.refuse("invalid_input", "One of these lies at a service. Match its payout instead.") if items.any?(&.service)
      size = Money.format(line.size)
      missing = items.sum(&.net) - line.size
      return if missing == 0
      Northstar.refuse("unbalanced", "These come to #{Money.format(-missing)} less than #{size}.") if missing < 0
      Northstar.refuse("unbalanced", "These come to #{Money.format(missing)} more than #{size}.") unless line.inward?
      gross = items.sum(&.amount)
      unless BankLines::MatchService.plausible_fee?(gross - line.size, gross)
        Northstar.refuse("unbalanced", "#{Money.format(missing)} is missing. That is more than #{MAX_FEE_PERCENT}%, too much for a fee.")
      end
      return if accept_fee
      Northstar.refuse("unbalanced", "#{Money.format(missing)} is missing. Accept it as a fee, or choose something else.")
    end

    # Records a payment on each document, then settles them all with the one bank line.
    private def pay_invoices(line : BankLine, allocations : Array(Allocation), deposit : KeptDeposit?) : Explained
      Northstar.refuse("invalid_input", "Money going out does not pay an invoice.") unless line.inward?
      check_choices(allocations.map(&.invoice_id), "The same invoice is chosen twice.")
      deposit.try { |kept| check_customer(kept.customer_id) }
      request = deposit.try { |kept| payable(kept) }
      check_amounts(line, [deposit.try(&.amount), *allocations.map(&.amount)].compact)
      pay(line, allocations, deposit, request) do |allocation|
        invoice = @books.invoice(allocation.invoice_id) || Northstar.refuse("not_found", "One of these invoices does not exist.")
        paid = Invoices::RecordPaymentService.new(@books, @actor_id, @now).call(invoice.id, invoice.revision, allocation.amount, booked_on(line))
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

    private def pay(line : BankLine, allocations : Array(T), deposit : KeptDeposit? = nil, request : DepositRequest? = nil, & : T -> {JournalEntry?, CreatedPayment}) : Explained forall T
      entries = [] of JournalEntry
      created = allocations.map do |allocation|
        entry, payment = yield allocation
        entry.try { |posted| entries << posted }
        payment
      end
      paid = created.map(&.payment_id)
      entries << (deposit ? settle_and_keep(line, paid, deposit, request) : settle(line, paid, accept_fee: false))
      Explained.new(entries, created)
    end

    # A request is paid in whole, or it stays open.
    private def payable(deposit : KeptDeposit) : DepositRequest?
      id = deposit.request_id || return
      request = @books.deposit_request(id) || Northstar.refuse("not_found", "This deposit request does not exist.")
      Northstar.refuse("wrong_state", "This deposit request is not open.") unless request.open?
      Northstar.refuse("invalid_input", "This deposit request is for another customer.") if request.customer_id != deposit.customer_id
      return request if request.amount == deposit.amount
      Northstar.refuse("unbalanced", "This request is for #{Money.format(request.amount)}. Keep the money without it, then withdraw the request.")
    end

    # What paid no invoice stays with the company, and is owed to the customer.
    private def settle_and_keep(line : BankLine, payment_ids : Array(String), deposit : KeptDeposit, request : DepositRequest?) : JournalEntry
      paid = line.size - deposit.amount
      lines = [JournalLine.debit("1010", line.size)]
      lines << JournalLine.credit("1030", paid) if paid > 0
      entry = post(line, SourceType::SETTLEMENT, lines << JournalLine.credit("2300", deposit.amount))
      @books.settle(@books.clearing_items(payment_ids), line) unless payment_ids.empty?
      keep(deposit.customer_id, deposit.amount, entry, from: line, pays: request)
      entry
    end

    # Customers got back what they had paid ahead.
    private def pay_deposits_back(line : BankLine, allocations : Array(DepositAllocation)) : JournalEntry
      Northstar.refuse("invalid_input", "Money coming in does not pay a deposit back.") if line.inward?
      check_choices(allocations.map(&.deposit_id), "The same deposit is chosen twice.")
      deposits = allocations.map { |allocation| {refundable(allocation.deposit_id, allocation.amount, line.on), allocation.amount} }
      check_amounts(line, allocations.map(&.amount))
      # Several small ones count as the one they add up to.
      OwnersLimit.check(@books, @actor_id, deposits.sum(0_i64) { |deposit, amount| deposit.refunded + amount })
      entry = post(line, SourceType::SETTLEMENT, [JournalLine.debit("2300", line.size), JournalLine.credit("1010", line.size)], on: refund_day(deposits.map(&.first), booked_on(line)))
      deposits.each { |deposit, amount| pay_back(deposit, amount, entry, from: line) }
      entry
    end

    private def check_amounts(line : BankLine, amounts : Array(Cents)) : Nil
      # Few enough and small enough that their sum stays a whole number of cents.
      Northstar.refuse("invalid_input", "The amount must be above zero.") unless amounts.all?(&.in?(1..Money::MAX // MAX_CHOICES))
      left = line.size - amounts.sum(0_i64)
      Northstar.refuse("unbalanced", "#{Money.format(left)} is left to match.") if left > 0
      Northstar.refuse("unbalanced", "This is #{Money.format(-left)} more than the bank #{line.inward? ? "received" : "paid out"}.") if left < 0
    end

    private def post_direct(line : BankLine, account : String) : JournalEntry
      @books.chart.check_direct(account)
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

    private def post(line : BankLine, type : SourceType, lines : Array(JournalLine), on : Day = booked_on(line)) : JournalEntry
      journal.post EntryDraft.new(
        posting_date: on, source: Source.new(type: type, id: line.id), description: line.description, lines: lines,
        idempotency_key: "#{line.id}-r#{line.revision}",
      )
    end
  end
end
