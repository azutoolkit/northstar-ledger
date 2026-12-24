module Northstar
  # Reads PayPal's list of transactions. PayPal has no payouts, only a balance: what was withdrawn to the bank is made of
  # all that happened since the withdrawal before it, and the rest stays for the next one.
  class Connections::PayPalHistory
    # PayPal may take three hours until it lists something. A withdrawal is read when nothing before it can be missing.
    COMPLETE_AFTER = 4.hours
    # Between the balance and the bank, in either direction.
    BANK = /\AT0[34]/
    # The bank sent a withdrawal back.
    RETURNED = "T1101"
    # They lock a part of the balance, or free it, and change nothing about what it is.
    HOLDS    = /\A(T15|T21|T1105|T111[01])/
    REFUNDS  = %w[T1107 T1115 T1120]
    DISPUTES = %w[T1106 T1201 T1202 T1205 T1207 T1208]
    # What was done, and has moved money. V is one that was undone later, by a transaction of its own.
    DONE = %w[S V]

    # It is on its way to the bank and may still fail.
    PENDING = "P"

    record Row, id : String, code : String, at : Time, amount : Cents, fee : Cents, about : String?, balance : Cents?, pending : Bool do
      def bank? : Bool
        code.matches?(BANK)
      end
    end

    @rows : Array(Row)
    @returned : Set(String)

    def initialize(details : Array(JSON::Any), @known : Set(String), @now : Time)
      rows = details.compact_map { |detail| read(detail["transaction_info"]) }.uniq! { |row| {row.id, row.code} }.sort_by!(&.at)
      waiting, @rows = rows.partition(&.pending)
      # What stays after a withdrawal is known only when all before it are certain.
      @certain_until = {waiting.first?.try(&.at), @now - COMPLETE_AFTER}.to_a.compact.min.as(Time)
      @returned = @rows.select(&.code.==(RETURNED)).compact_map(&.about).to_set
    end

    def news : ServiceNews
      moves = @rows.compact_map { |row| move(row) }
      ServiceNews.new(moves.select { |move| move.kind.refund? || move.kind.dispute? }, payouts, {} of String => Cents)
    end

    private def payouts : Array(ServiceNews::Sent)
      # One that never was in the books and came back is as if it had not happened.
      ends = @rows.select { |row| row.bank? && (@known.includes?(row.id) || (row.at < @certain_until && !@returned.includes?(row.id))) }
      before = nil
      ends.map do |row|
        sent(row, before).tap { before = row }
      end
    end

    private def sent(row : Row, before : Row?) : ServiceNews::Sent
      earlier, inside = @rows.select { |one| one.at <= row.at }.partition { |one| before && one.at <= before.at }
      status = @returned.includes?(row.id) ? PayoutStatus::FAILED : PayoutStatus::SENT
      moves = inside.compact_map { |one| move(one) }
      # What lay there before the company connected it is known only from the balance.
      left = row.balance || {moves.sum(0_i64) { |one| one.amount - one.fee } + row.amount, 0_i64}.max if before.nil? && @known.empty?
      moves << ServiceNews::Move.new("fee of #{row.id}", MovementKind::FEE, Dates.of(row.at), 0_i64, row.fee) unless row.fee == 0
      ServiceNews::Sent.new(row.id, Dates.of(row.at), -row.amount, status, moves, left, returned_since(before), earlier.compact_map { |one| move(one) })
    end

    # The next one takes along what the bank sent back before.
    private def returned_since(before : Row?) : Array(Cents)
      return [] of Cents unless before
      @rows.select { |row| row.at <= before.at && @known.includes?(row.id) && @returned.includes?(row.id) }.map { |row| -row.amount }
    end

    private def move(row : Row) : ServiceNews::Move?
      return if row.bank? || row.code == RETURNED || row.code.matches?(HOLDS)
      on = Dates.of(row.at)
      case row.code
      when .in?(REFUNDS)          then ServiceNews::Move.new(row.id, MovementKind::REFUND, on, row.amount, row.fee, row.about)
      when .in?(DISPUTES)         then ServiceNews::Move.new("#{row.code} #{row.id}", MovementKind::DISPUTE, on, row.amount, row.fee, row.about)
      when .starts_with?("T01")   then ServiceNews::Move.new("#{row.code} #{row.id}", MovementKind::FEE, on, 0_i64, row.fee - row.amount)
      when .starts_with?("T00")   then ServiceNews::Move.new(row.id, MovementKind::PAYMENT, on, row.amount, row.fee, row.id)
      when .in?("T1108", "T1109") then ServiceNews::Move.new("#{row.code} #{row.id}", MovementKind::FEE, on, 0_i64, row.fee - row.amount)
      else                             ServiceNews::Move.new("#{row.code} #{row.id}", MovementKind::OTHER, on, row.amount, row.fee)
      end
    end

    # Nil for what was refused or is not done yet, and for other currencies, which have balances of their own.
    private def read(info : JSON::Any) : Row?
      amount = info["transaction_amount"]
      code = info["transaction_event_code"].as_s
      pending = info["transaction_status"].as_s == PENDING && code.matches?(BANK)
      return unless (pending || info["transaction_status"].as_s.in?(DONE)) && amount["currency_code"].as_s == "USD"
      Row.new(
        id: info["transaction_id"].as_s, code: code, pending: pending, at: Time::Format::ISO_8601_DATE_TIME.parse(info["transaction_initiation_date"].as_s),
        amount: PayPal.cents(amount), fee: info["fee_amount"]?.try { |fee| -PayPal.cents(fee) } || 0_i64,
        about: info["paypal_reference_id"]?.try(&.as_s?), balance: info["ending_balance"]?.try { |balance| PayPal.cents(balance) if balance["value"]?.try(&.as_s?).presence },
      )
    end
  end
end
