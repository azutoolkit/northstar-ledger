module Northstar
  # Everything there is to do at Plaid, in an order in which nothing gets lost: first what nobody knows the outcome of, then the
  # news, then what is missing, then what can be paid. One worker at a time.
  class Transfers::RunService
    # A worker says before each payment that it is still there. One that stopped is not waited for longer than this.
    HOLD = 5.minutes

    WAITING = 2.minutes
    QUIET   = 30.minutes
    SOON    = 5.minutes
    LONGEST = 1.day
    # Somebody may set it up.
    NOT_HERE = 1.hour

    SHORT  = "There is not enough money at Plaid, and Northstar asked your bank once already. Move money there in Plaid's dashboard, or cancel this payment."
    FAILED = "The money from your bank did not get to Plaid. Move money there in Plaid's dashboard, or cancel this payment."

    def initialize(@org_id : Int64)
      @worker = Random::Secure.hex(8)
      @follow = Transfers::FollowService.new(@org_id)
      @deposits = Transfers::DepositService.new(@org_id)
      @refusals = {} of String => String
    end

    # Answers how long to wait until the next time.
    def call : Time::Span
      return NOT_HERE unless Connections::PlaidTransfer.for?(@org_id)
      @follow.begin unless Books.view(@org_id, &.plaid_money_row)
      return SOON unless hold
      begin
        run
      ensure
        Books.view(@org_id, &.leave_plaid(@worker))
      end
    rescue ex : Connections::Provider::Busy
      (ex.pause || SOON).clamp(10.seconds, LONGEST)
    rescue ex : Connections::Plaid::Refused
      refused_altogether(ex)
    rescue ex : Connections::Provider::Silent | KeyError | TypeCastError | Time::Format::Error
      Outbox::Log.warn { ex.message }
      SOON
    end

    private def run : Time::Span
      Books.view(@org_id, &.unanswered_transfers).each { |row| about(row.run_id, row.bill_id, &.look(row)) if hold }
      @deposits.look
      # One of those may be in the news, and could not be told apart yet.
      @follow.read if @refusals.empty?
      available = @follow.balance
      asked = @deposits.call(available)
      # What comes counts from now on, or this would look like too little.
      @follow.balance if pay(available) || asked
      Books.change(@org_id) { |books| tell(books) }
      Books.view(@org_id, &.plaid_runs).empty? ? QUIET : WAITING
    end

    # What is there goes out, also when something larger before it has to wait. Answers whether anything did.
    private def pay(available : Cents) : Bool
      left = available
      Books.view(@org_id, &.plaid_runs).each do |run|
        run.items.select(&.open?).each do |item|
          next if item.amount > left
          return left < available unless hold
          case about(run.id, item.bill_id, &.call)
          when .sent?  then left -= item.amount
          when .short? then return left < available
          end
        end
      end
      left < available
    end

    # One that is refused holds up no other.
    private def about(run_id : String, bill_id : String, & : Transfers::SendService -> Transfers::SendService::Outcome) : Transfers::SendService::Outcome
      yield Transfers::SendService.new(@org_id, run_id, bill_id)
    rescue ex : Connections::Plaid::Refused
      Outbox::Log.warn { ex.message }
      @refusals[run_id] = refusal(ex)
      Transfers::SendService::Outcome::LEFT
    end

    # Why something still waits, if it will not go out by itself.
    private def tell(books : Books) : Nil
      money = books.plaid_money_row || return
      need = 0_i64
      books.plaid_runs.each do |run|
        need += run.items.select(&.open?).sum(&.amount)
        note(books, run, @refusals[run.id]? || (shortage(books, run) if need > money.available + money.arriving))
      end
    end

    private def shortage(books : Books, run : PaymentRun) : String?
      deposit = books.plaid_deposit(run.id) || return
      failed = deposit.refused || deposit.sweep_id.try { |id| books.sweep(id) }.try(&.failed_on)
      failed ? FAILED : SHORT
    end

    private def note(books : Books, run : PaymentRun, trouble : String?) : Nil
      books.save_payment_run(run.copy_with(trouble: trouble, revision: run.revision + 1)) unless run.trouble == trouble
    end

    # About our keys, or Transfer is not switched on.
    private def refused_altogether(refused : Connections::Plaid::Refused) : Time::Span
      Outbox::Log.warn { refused.message }
      Books.change(@org_id) { |books| books.plaid_runs.each { |run| note(books, run, refusal(refused)) } }
      SOON
    end

    private def refusal(refused : Connections::Plaid::Refused) : String
      "Plaid does not take this from Northstar (#{refused.code}). It is tried again by itself."
    end

    private def hold : Bool
      Books.view(@org_id, &.hold_plaid(@worker, HOLD))
    end
  end
end
