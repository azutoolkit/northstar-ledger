module Northstar
  # Pays one bill through Plaid, never twice: it is written down before Plaid is asked, one permission makes one payment, and while
  # nobody knows whether it was made, it is looked for and not made anew.
  class Transfers::SendService
    # A permission ends after an hour. This much earlier it is not used any more, so that no request arrives too late.
    USABLE = 45.minutes
    # Then every request with it has ended for sure.
    OVER = 90.minutes

    NEVER_SENT = "Plaid did not answer, and does not know this payment. Prepare it again."

    enum Outcome
      SENT
      # Not enough money lies there yet.
      SHORT
      # Nothing to do, or nothing to do yet.
      LEFT
    end

    def initialize(@org_id : Int64, @run_id : String, @bill_id : String)
    end

    def call : Outcome
      claim = note(&.claim(@run_id, @bill_id)) || return Outcome::LEFT
      return look(claim.row) if claim.row.authorization_id
      row, payee = permitted(claim) || return @short ? Outcome::SHORT : Outcome::LEFT
      send(claim, row, payee)
    end

    # What a worker left when it stopped, or Plaid when it did not answer.
    def look(row : PlaidTransferRow) : Outcome
      permission_id, since = row.authorization_id, row.authorized_at
      # Nobody has asked for the payment itself yet.
      return left(&.rest(@run_id, @bill_id)) unless permission_id && since
      if transfer_id = Connections::PlaidTransfer.sent_with(permission_id, since)
        settle(transfer_id)
        return Outcome::SENT
      end
      age = Azu::Clock.now - since
      return left(&.refused(@run_id, @bill_id, NEVER_SENT)) if age > OVER
      return Outcome::LEFT if age > USABLE
      claim = note(&.claim(@run_id, @bill_id)) || return Outcome::LEFT
      payee = Books.view(@org_id, &.plaid_payee(claim.account)) || return Outcome::LEFT
      settle(make(claim, permission_id, payee))
      Outcome::SENT
    end

    @short = false

    # Until here nothing can have left, so whatever goes wrong it may be tried again.
    private def permitted(claim : Transfers::NoteService::Claim) : {PlaidTransferRow, Connections::PlaidTransfer::Payee}?
      payee = payee(claim.account)
      permission = Connections::PlaidTransfer.permission(payee, claim.account.holder, claim.account.business, claim.item.amount, claim.row.key)
      if id = permission.id
        return note(&.permitted(@run_id, @bill_id, id)).try { |row| {row, payee} }
      end
      @short = permission.short
      permission.short ? note(&.rest(@run_id, @bill_id, anew: true)) : note(&.refused(@run_id, @bill_id, permission.reason || "Plaid did not allow this payment."))
      nil
    rescue ex
      note(&.rest(@run_id, @bill_id))
      # The next time, Plaid is told of the account anew.
      Books.change(@org_id, &.save_plaid_payee(claim.account, nil)) if ex.is_a?(Connections::Plaid::Refused) && ex.code == Connections::PlaidTransfer::NO_ACCESS
      raise ex
    end

    private def send(claim : Transfers::NoteService::Claim, row : PlaidTransferRow, payee : Connections::PlaidTransfer::Payee) : Outcome
      settle(make(claim, row.authorization_id || raise("A payment without a permission"), payee))
      Outcome::SENT
    rescue ex : Connections::Plaid::Refused
      # The first request was refused, so there was none that was not.
      left(&.refused(@run_id, @bill_id, "Plaid did not take this payment (#{ex.code})."))
    end

    private def make(claim : Transfers::NoteService::Claim, permission_id : String, payee : Connections::PlaidTransfer::Payee) : String
      text = claim.item.number.gsub(/[^A-Za-z0-9 ]/, "").strip[0, Connections::PlaidTransfer::TEXT_SIZE].presence || "PAYMENT"
      Connections::PlaidTransfer.send(payee, permission_id, claim.item.amount, text, claim.row.key)
    end

    # The person who released it last has paid it.
    private def settle(transfer_id : String) : Nil
      Books.change(@org_id) do |books|
        run = books.payment_run(@run_id) || raise "Payment #{@run_id} is missing"
        Transfers::NoteService.new(books, run.releases.last.by, books.now).paid(@run_id, @bill_id, transfer_id)
      end
    end

    private def payee(account : VendorAccount) : Connections::PlaidTransfer::Payee
      known, numbers = Books.view(@org_id) { |books| {books.plaid_payee(account), books.numbers_of(account)} }
      return known if known
      payee = Connections::PlaidTransfer.payee(numbers)
      Books.change(@org_id, &.save_plaid_payee(account, payee))
      payee
    end

    private def left(& : Transfers::NoteService -> _) : Outcome
      note { |service| yield service }
      Outcome::LEFT
    end

    private def note(& : Transfers::NoteService -> T) : T forall T
      Books.change(@org_id) { |books| yield Transfers::NoteService.new(books, Transfers::FollowService::AGENT, books.now) }
    end
  end
end
