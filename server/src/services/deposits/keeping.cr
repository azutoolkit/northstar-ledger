module Northstar
  # How a deposit gets into the books and out again, whichever way the money moved: a line of the bank, or a movement at a
  # service.
  module Deposits::Keeping
    private def check_customer(id : String?) : String
      id = nil unless id && @books.customer(id)
      id || Northstar.refuse("invalid_input", "Choose whose deposit this is.")
    end

    private def keep(customer_id : String, amount : Cents, entry : JournalEntry, from : BankLine | Movement, pays : DepositRequest? = nil) : Deposit
      deposit = Deposit.new(
        id: "deposit-#{from.id}-r#{from.revision}", customer_id: customer_id, on: entry.posting_date, came_on: from.on,
        owed_on: entry.posting_date, amount: amount, line_id: from.is_a?(BankLine) ? from.id : nil, movement_id: from.is_a?(Movement) ? from.id : nil,
        entry_id: entry.id, voided: false, revision: 1,
      )
      @books.add_deposit(deposit)
      if pays
        paid = pays.copy_with(deposit_id: deposit.id, revision: pays.revision + 1)
        @books.save_deposit_request(paid)
        CheckoutWatching.look_again(@books, paid)
      end
      deposit
    end

    # What was used or paid back of it would have come from nowhere.
    private def check_removable(deposit : Deposit) : Nil
      Northstar.refuse("not_reversible", "This deposit is used on an invoice. Take that back first.") unless deposit.uses.empty?
      Northstar.refuse("not_reversible", "Some of this deposit was paid back. Take that back first.") unless deposit.refunds.empty?
    end

    private def remove(deposit : Deposit) : Nil
      # Then nobody has paid the request either.
      @books.request_paid_by(deposit).try { |request| @books.save_deposit_request(request.copy_with(deposit_id: nil, revision: request.revision + 1)) }
      @books.save_deposit(deposit.copy_with(voided: true, revision: deposit.revision + 1))
    end

    # Refuses unless this much of a deposit can have been paid back with money that left on this day.
    private def refundable(id : String, amount : Cents, on : Day) : Deposit
      deposit = @books.deposit(id)
      Northstar.refuse("not_found", "One of these deposits does not exist.") if deposit.nil? || deposit.voided
      Northstar.refuse("invalid_input", "This deposit came after this money left.") if on < deposit.came_on
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      return deposit if amount <= deposit.left
      Northstar.refuse("overpaid", "Only #{Money.format(deposit.left)} is left of this deposit.#{" Take back what was used of it first." unless deposit.uses.empty?}")
    end

    private def pay_back(deposit : Deposit, amount : Cents, entry : JournalEntry, from : BankLine | Movement) : Nil
      refund = DepositRefund.new(
        id: "#{deposit.id}-#{from.id}-r#{from.revision}", on: entry.posting_date, amount: amount,
        line_id: from.is_a?(BankLine) ? from.id : nil, movement_id: from.is_a?(Movement) ? from.id : nil, entry_id: entry.id,
      )
      @books.add_deposit_refund(deposit.id, refund)
      @books.save_deposit(deposit.copy_with(refunds: deposit.refunds + [refund], revision: deposit.revision + 1))
    end

    # The day to post a refund to: not before the books owe the money, or 2300 would be below zero in between.
    private def refund_day(deposits : Array(Deposit), day : Day) : Day
      deposits.reduce(day) { |latest, deposit| {latest, deposit.owed_on}.max }
    end

    # As if nothing had been paid back with this entry, from the day on that it was reversed.
    private def owe_deposits_again(entry : JournalEntry, reversal : JournalEntry) : Nil
      @books.deposits_paid_back_by(entry).each do |deposit|
        @books.save_deposit(deposit.copy_with(owed_on: refund_day([deposit], reversal.posting_date), refunds: deposit.refunds.reject(&.entry_id.==(entry.id)), revision: deposit.revision + 1))
      end
      @books.take_back_deposit_refunds(entry, reversal)
    end
  end
end
