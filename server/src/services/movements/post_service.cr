require "./changing"

module Northstar
  # Says what money that moved at a service was. The same as `src/ledger/deciding.ts` in the interface.
  class Movements::PostService
    include CommandService
    include Movements::Changing

    KINDS = {
      MovementKind::REFUND => "refund", MovementKind::DISPUTE => "dispute", MovementKind::FEE => "fee",
      MovementKind::PAYMENT => "payment", MovementKind::OTHER => "money",
    }

    def call(id : String, revision : Int32, how : MovementReason) : Movements::ChangeResponse
      movement = movement(id, revision)
      Northstar.refuse("already_decided", "Nothing is left to say about this.") unless movement.undecided?
      to, lines = explain(movement, how)
      entry = journal.post EntryDraft.new(
        # Its own day, or today when that month is locked, as with a bank line.
        posting_date: @books.period_open?(movement.on) ? movement.on : Dates.of(@now),
        source: Source.new(type: SourceType::MOVEMENT, id: movement.id), description: label(movement), lines: lines,
        idempotency_key: "#{movement.id}-r#{movement.revision}",
      )
      # Its payout may have waited for nothing else.
      BankMatching.ask(@books) if movement.payout_id
      finish("post_movement", movement, MovementPosted.new(to: to, entry_id: entry.id), entry)
    end

    private def explain(movement : Movement, how : MovementReason) : {String, Array(JournalLine)}
      case how
      in ReturnReason   then {how.kind, as_return(movement)}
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

    private def to_account(movement : Movement, account : String) : Array(JournalLine)
      unless Chart.direct?(account)
        Northstar.refuse("invalid_input", "#{Chart.find(account).name} only changes through its own documents.")
      end
      size = movement.amount.abs
      OwnersLimit.check(@books, @actor_id, size)
      held, other = JournalLine.debit("1030", size), JournalLine.credit(account, size)
      movement.amount > 0 ? [held, other] : [other.reversed, held.reversed]
    end

    # "Square refund, Oakline Grocers, invoice 1008"
    private def label(movement : Movement) : String
      name = "#{PaymentService::NAMES[movement.service]} #{KINDS[movement.kind]}"
      return name unless invoice = movement.invoice_id.try { |id| @books.invoice(id) }
      "#{name}, #{@books.customer(invoice.customer_id).try(&.name) || "Unknown customer"}, invoice #{invoice.called}"
    end
  end
end
