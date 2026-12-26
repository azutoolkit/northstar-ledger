require "./changing"
require "../deposits/keeping"

module Northstar
  # Says what money that moved at a service was. The same as `src/ledger/deciding.ts` in the interface.
  class Movements::PostService
    include CommandService
    include Movements::Changing
    include Deposits::Keeping

    KINDS = {
      MovementKind::REFUND => "refund", MovementKind::DISPUTE => "dispute", MovementKind::FEE => "fee",
      MovementKind::PAYMENT => "payment", MovementKind::OTHER => "money",
    }

    def call(id : String, revision : Int32, how : MovementReason) : Movements::ChangeResponse
      movement = movement(id, revision)
      Northstar.refuse("already_decided", "Nothing is left to say about this.") unless movement.undecided?
      to, lines = explain(movement, how)
      entry = journal.post EntryDraft.new(
        posting_date: booked_on(movement, how),
        source: Source.new(type: SourceType::MOVEMENT, id: movement.id), description: label(movement), lines: lines,
        idempotency_key: "#{movement.id}-r#{movement.revision}",
      )
      # Its payout may have waited for nothing else.
      BankMatching.ask(@books) if movement.payout_id
      movement = with_deposit(movement, how, entry) if how.is_a?(DepositReason)
      finish("post_movement", movement, MovementPosted.new(to: to, entry_id: entry.id), entry)
    end

    private def explain(movement : Movement, how : MovementReason) : {String, Array(JournalLine)}
      case how
      in ReturnReason   then {how.kind, as_return(movement)}
      in DepositReason  then {how.kind, as_deposit(movement, how.customer_id)}
      in AccountReason  then {how.account, to_account(movement, how.account)}
      in MovementReason then raise "Unknown reason #{how.class}"
      end
    end

    # Several small ones count as the one they add up to, as credit notes do.
    private def as_return(movement : Movement) : Array(JournalLine)
      invoice = movement.invoice_id.try { |id| @books.invoice(id) }
      if movement.amount > 0 || invoice.nil?
        Northstar.refuse("invalid_input", "Only money given back on an invoice is a return. Choose an account.")
      end
      amount = -movement.amount
      before = invoice.credited + returned_on(invoice)
      Northstar.refuse("invalid_input", "This is more than the invoice was for. Choose an account.") if before + amount > invoice.total
      OwnersLimit.check(@books, @actor_id, before + amount)
      invoice.return_lines(before, amount, from: "1030")
    end

    private def returned_on(invoice : Invoice) : Cents
      @books.movements_on(invoice.id).select { |movement| movement.posted.try(&.to) == "return" }.sum(0_i64) { |movement| -movement.amount }
    end

    # What came is owed to the customer until it is used, and what went back is owed no longer.
    private def as_deposit(movement : Movement, customer_id : String?) : Array(JournalLine)
      if movement.amount > 0
        check_customer(customer_id)
        return [JournalLine.debit("1030", movement.amount), JournalLine.credit("2300", movement.amount)]
      end
      id = movement.deposit_id || Northstar.refuse("invalid_input", "This gives no deposit back. Choose an account.")
      deposit = refundable(id, -movement.amount, movement.on)
      OwnersLimit.check(@books, @actor_id, deposit.refunded - movement.amount)
      [JournalLine.debit("2300", -movement.amount), JournalLine.credit("1030", -movement.amount)]
    end

    # The deposit it became, or without what it gave back. The request it was meant for is paid, if it is still open.
    private def with_deposit(movement : Movement, how : DepositReason, entry : JournalEntry) : Movement
      if movement.amount > 0
        customer_id = check_customer(how.customer_id)
        request = movement.request_id.try { |id| @books.deposit_request(id) }
        pays = request if request && request.customer_id == customer_id && request.due == movement.amount
        kept = keep(customer_id, movement.amount, entry, from: movement, pays: pays)
        @books.give_back(movement, kept.id)
        return movement.copy_with(deposit_id: kept.id)
      end
      movement.deposit_id.try { |id| @books.deposit(id) }.try { |deposit| pay_back(deposit, -movement.amount, entry, from: movement) }
      movement
    end

    # Its own day, or today when that month is locked, as with a bank line. No deposit is given back before it was owed.
    private def booked_on(movement : Movement, how : MovementReason) : Day
      day = @books.period_open?(movement.on) ? movement.on : Dates.of(@now)
      back = movement.deposit_id.try { |id| @books.deposit(id) } if how.is_a?(DepositReason) && movement.amount < 0
      back ? refund_day([back], day) : day
    end

    private def to_account(movement : Movement, account : String) : Array(JournalLine)
      @books.chart.check_direct(account)
      size = movement.amount.abs
      OwnersLimit.check(@books, @actor_id, size)
      held, other = JournalLine.debit("1030", size), JournalLine.credit(account, size)
      movement.amount > 0 ? [held, other] : [other.reversed, held.reversed]
    end

    # "Square refund, Oakline Grocers, invoice 1008"
    private def label(movement : Movement) : String
      name = "#{PaymentService::NAMES[movement.service]} #{KINDS[movement.kind]}"
      document = @books.sent(SentDocument.new(movement.invoice_id, movement.request_id)) || return name
      word = document.is_a?(Invoice) ? "invoice" : "deposit request"
      "#{name}, #{@books.customer(document.customer_id).try(&.name) || "Unknown customer"}, #{word} #{document.called}"
    end
  end
end
