module Northstar
  # Writes down what a service says happened: payments, their fees, refunds and disputes, and payouts with all that is in
  # them. Everything has a name of the service's own and is written once, however often it is told.
  class Payouts::RecordService
    include CommandService

    # A payment that arrives when nothing, or less, is owed is not lost: a person says what it was.
    def take(payment : OnlinePayment, document : SentDocument) : Nil
      return if @books.payment_known?(payment.service, payment.outside_id)
      invoice = document.invoice_id.try { |id| @books.invoice(id) }
      paid = pay(payment, invoice) if invoice && payment.amount <= invoice.due
      return remember(payment, document, paid) if paid
      add_movement(payment.service, ServiceNews::Move.new(payment.outside_id, MovementKind::PAYMENT, day(payment.on), payment.amount, payment.fee || 0_i64, payment.outside_id), document)
      keep(payment) if document.request_id
    end

    # `account_id` is whose news it is. Another account that was connected before has a balance of its own.
    def call(service : String, account_id : String, news : ServiceNews) : Nil
      news.fees.each do |payment_id, fee|
        @books.payment_waiting(service, payment_id).try { |payment| @books.save_fee(payment, fee) if payment.fee != fee }
      end
      news.moves.each { |move| expect(service, move) }
      news.payouts.each { |sent| record(service, account_id, sent) }
      BankMatching.ask(@books) unless news.payouts.empty?
    end

    private def pay(payment : OnlinePayment, invoice : Invoice) : Invoices::ChangeResponse?
      on = {day(payment.on), invoice.issue_date}.max
      Invoices::RecordPaymentService.new(@books, @actor_id, @now)
        .call(invoice.id, invoice.revision, payment.amount, on: @books.period_open?(on) ? on : today, online: payment)
    rescue ex : Refusal
      Outbox::Log.warn { "A payment for invoice #{invoice.id} was left for a person: #{ex.message}" }
      nil
    end

    # Nobody sent a command, and the books still say what was done and why.
    private def remember(payment : OnlinePayment, document : SentDocument, made : Invoices::ChangeResponse | Movements::ChangeResponse) : Nil
      command = {do: "record an online payment", with: {service: payment.service, paymentId: payment.outside_id, invoiceId: document.invoice_id, requestId: document.request_id}.to_h.compact}
      key = "#{Commands::OnceService::AUTOMATIC}#{payment.service}-#{payment.outside_id}"
      @books.add_receipt(key, Receipt.new(actor_id: @actor_id, command: JSON.parse(command.to_json), outcome: JSON.parse(made.to_json)))
    end

    # What pays a deposit request is that customer's deposit, unless it was withdrawn or paid already.
    private def keep(payment : OnlinePayment) : Nil
      movement = @books.movement_called(payment.service, payment.outside_id) || return
      request = movement.request_id.try { |id| @books.deposit_request(id) }
      return unless request && request.due == movement.amount
      reason = DepositReason.new(customer_id: request.customer_id)
      remember(payment, SentDocument.of(request), Movements::PostService.new(@books, @actor_id, @now).call(movement.id, movement.revision, reason))
    rescue ex : Refusal
      Outbox::Log.warn { "A payment for a deposit request was left for a person: #{ex.message}" }
    end

    # A refund is known before the payout it lowers. Only those of our own payments matter here.
    private def expect(service : String, move : ServiceNews::Move) : Nil
      return if @books.movement_called(service, move.outside_id) || !ours?(service, move)
      add_movement(service, move)
    end

    private def ours?(service : String, move : ServiceNews::Move) : Bool
      move.payment_id.try { |id| @books.payment_known?(service, id) } || false
    end

    private def add_movement(service : String, move : ServiceNews::Move, document : SentDocument? = nil, payout : Payout? = nil) : Nil
      # Giving back a payment that never counted for its invoice is no return of what was sold.
      invoice_id = document.try(&.invoice_id) || move.payment_id.try { |id| @books.invoice_settled_by(service, id) }
      # What goes back may have been kept as a deposit, now or later.
      paid = move.payment_id.try { |id| @books.movement_called(service, id) } if move.amount < 0
      movement = Movement.new(
        id: UUID.random.to_s, service: service, kind: move.kind, on: day(move.on), amount: move.amount, fee: move.fee,
        invoice_id: invoice_id, deposit_id: paid.try(&.deposit_id), request_id: document.try(&.request_id) || paid.try(&.request_id),
        payment_id: paid.try(&.id), payout_id: payout.try(&.id), revision: 1,
      )
      @books.add_movement(movement, outside_id: move.outside_id)
    end

    private def record(service : String, account_id : String, sent : ServiceNews::Sent) : Nil
      if known = @books.payout_called(service, sent.outside_id)
        fail(known) if sent.status.failed? && known.status.sent? && known.bank_line_id.nil?
        return
      end
      # The bank never shows it, so nothing could ever settle it.
      return Outbox::Log.warn { "#{service} made a payout of nothing: #{sent.outside_id}" } if sent.amount == 0
      # Where payouts take along what the one before left, all of them are linked, so that one that fails finds the others.
      previous = @books.last_payout(service, account_id) if sent.status.sent? && sent.left.nil?
      carried, returned = previous.try(&.left) || 0_i64, returned(service, account_id, sent)
      left = sent.left || left(service, sent, carried, returned)
      payout = Payout.new(
        id: UUID.random.to_s, service: service, on: sent.on, amount: sent.amount, left: left, previous_id: previous.try(&.id), status: sent.status,
      )
      @books.add_payout(payout, outside_id: sent.outside_id, account_id: account_id)
      explained = carried + returned.sum(0_i64) { |one| take_over(one, payout) }
      add_rest(service, payout, sent, fill(service, payout, sent.moves + late(service, sent), explained))
    end

    # Nobody can take out more than there is. If it seems so, money came in that Northstar does not know, and it is left
    # to a person like everything else without a name.
    private def left(service : String, sent : ServiceNews::Sent, carried : Cents, returned : Array(Payout)) : Cents
      left = carried + returned.sum(0_i64) { |one| worth(one) } + sent.moves.sum(0_i64) { |move| move.amount - move.fee } +
             late(service, sent).sum(0_i64) { |move| move.amount - move.fee } - sent.amount
      {left, 0_i64}.max
    end

    # The bank sent it back. If another one followed already, that one had all of this as well, and every one after it left
    # that much more. None of them is matched, because they are matched in order.
    private def fail(payout : Payout) : Nil
      following = @books.payout_after(payout)
      @books.fail_payout(payout)
      return unless following
      take_over(payout, following)
      @books.save_rest(following.copy_with(previous_id: payout.previous_id, left: following.left + payout.amount))
      while following = @books.payout_after(following)
        @books.save_rest(following.copy_with(left: following.left + payout.amount))
      end
    end

    # What came back from the bank goes out again, with everything that was in it.
    private def returned(service : String, account_id : String, sent : ServiceNews::Sent) : Array(Payout)
      waiting = @books.payouts_returned(service, account_id)
      sent.returned.compact_map do |amount|
        waiting.index { |one| one.amount == amount }.try { |index| waiting.delete_at(index) }
      end
    end

    private def worth(payout : Payout) : Cents
      @books.payments_in(payout).sum(0_i64) { |payment| payment.amount - (payment.fee || 0_i64) } +
        @books.movements_in(payout).sum(0_i64) { |movement| movement.amount - movement.fee }
    end

    private def take_over(returned : Payout, payout : Payout) : Cents
      worth = worth(returned)
      @books.payments_in(returned).each { |payment| @books.put_in(payout, payment, payment.fee || 0_i64) }
      @books.movements_in(returned).each { |movement| @books.put_in(payout, movement, movement.fee) }
      worth
    end

    # A payment that took days to become certain is listed under the day it was begun.
    private def late(service : String, sent : ServiceNews::Sent) : Array(ServiceNews::Move)
      sent.late.select do |move|
        next true if move.kind.payment? && @books.payment_waiting(service, move.outside_id).try(&.amount) == move.amount
        movement = @books.movement_called(service, move.outside_id)
        movement && movement.payout_id.nil? && movement.amount == move.amount
      end
    end

    # Everything the books know by name is put in. Answers what is left of the payout, as {amount, fee}.
    private def fill(service : String, payout : Payout, moves : Array(ServiceNews::Move), explained : Cents) : {Cents, Cents}
      fees = 0_i64
      moves.each do |move|
        if put_in?(service, payout, move)
          explained += move.amount - move.fee
        else
          fees += move.fee
        end
      end
      {payout.amount + payout.left - explained + fees, fees}
    end

    private def put_in?(service : String, payout : Payout, move : ServiceNews::Move) : Bool
      payment = @books.payment_waiting(service, move.outside_id) if move.kind.payment?
      if payment && payment.amount == move.amount
        @books.put_in(payout, payment, move.fee)
      elsif movement = @books.movement_called(service, move.outside_id)
        return false if movement.payout_id || movement.amount != move.amount
        @books.put_in(payout, movement, move.fee)
      elsif move.kind.fee? || (!move.kind.other? && ours?(service, move))
        add_movement(service, move, payout: payout)
      else
        return false
      end
      true
    end

    # All that Northstar cannot name, such as sales in the company's shop, is one amount for a person to explain.
    private def add_rest(service : String, payout : Payout, sent : ServiceNews::Sent, rest : {Cents, Cents}) : Nil
      amount, fee = rest
      return if amount == 0 && fee == 0
      kind = amount == 0 ? MovementKind::FEE : MovementKind::OTHER
      add_movement(service, ServiceNews::Move.new("rest of #{sent.outside_id}", kind, sent.on, amount, fee), payout: payout)
    end

    # A clock somewhere else may be ahead of ours.
    private def day(on : Day) : Day
      {on, today}.min
    end

    private def today : Day
      Dates.of(@now)
    end
  end
end
