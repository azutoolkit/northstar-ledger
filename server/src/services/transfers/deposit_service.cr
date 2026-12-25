require "digest/sha256"

module Northstar
  # Moves what is missing at Plaid from the bank, at most once for each payment. If that does not work, a person has to look.
  class Transfers::DepositService
    # The same request again does nothing twice. How long Plaid remembers that is not written anywhere, so not for long.
    REPEATS = 12.hours
    # A request this old is not on its way any more.
    LOST = 1.hour

    def initialize(@org_id : Int64)
    end

    # Asks again for what got no answer, unless it is there already.
    def look : Nil
      Books.view(@org_id, &.unanswered_deposits).each do |deposit|
        run = Books.view(@org_id, &.payment_run(deposit.run_id)) || raise "Payment #{deposit.run_id} is missing"
        age = Azu::Clock.now - deposit.first_asked_at
        if moved = Connections::PlaidTransfer.deposited(deposit.amount, description(run), deposit.first_asked_at)
          settle(deposit, moved)
        elsif run.status.released? && age < REPEATS
          ask(run, deposit)
        elsif age > LOST
          refuse(deposit)
        end
      end
    end

    # What the payments that wait need, less what is there and what comes. Answers whether anything was asked for.
    def call(available : Cents) : Bool
      deposits = missing(available)
      deposits.each { |run, deposit| ask(run, deposit) }
      !deposits.empty?
    end

    private def missing(available : Cents) : Array({PaymentRun, PlaidDepositRow})
      Books.change(@org_id) do |books|
        have, need = available + books.arriving_at_plaid, 0_i64
        books.plaid_runs.compact_map do |run|
          need += run.items.select(&.open?).sum(&.amount)
          next if need <= have
          if books.plaid_deposit(run.id)
            # Asked for once already. The next payment does not collect it again, because nobody agreed to that.
            have = need
            next
          end
          deposit = PlaidDepositRow.new(run_id: run.id, amount: need - have, first_asked_at: Azu::Clock.now, sweep_id: nil, refused: false)
          books.add_plaid_deposit(deposit)
          have = need
          {run, deposit}
        end
      end
    end

    private def ask(run : PaymentRun, deposit : PlaidDepositRow) : Nil
      key = Digest::SHA256.hexdigest("deposit/#{@org_id}/#{run.id}")[0, Connections::PlaidTransfer::KEY_SIZE]
      settle(deposit, Connections::PlaidTransfer.deposit(deposit.amount, description(run), key))
    rescue ex : Connections::Plaid::Refused
      Outbox::Log.warn { ex.message }
      refuse(deposit)
    end

    private def settle(deposit : PlaidDepositRow, moved : Connections::PlaidTransfer::Moved) : Nil
      Books.change(@org_id) do |books|
        Transfers::MoveService.new(books, Transfers::FollowService::AGENT, books.now).call(moved)
        # One that failed at once was never written down.
        known = books.sweep(moved.id)
        books.save_plaid_deposit(known ? deposit.copy_with(sweep_id: known.id) : deposit.copy_with(refused: true))
      end
    end

    private def refuse(deposit : PlaidDepositRow) : Nil
      Books.change(@org_id, &.save_plaid_deposit(deposit.copy_with(refused: true)))
    end

    # What the bank may show.
    private def description(run : PaymentRun) : String
      "NS#{run.number}"[0, Connections::PlaidTransfer::TEXT_SIZE]
    end
  end
end
