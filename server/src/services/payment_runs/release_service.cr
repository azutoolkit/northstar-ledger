require "./changing"

module Northstar
  # One person's yes to a payment, or the second one. The money may leave after the last.
  class PaymentRuns::ReleaseService
    include CommandService
    include PaymentRuns::Changing

    # What one person released within this time counts together, so that splitting a payment does not get round the second.
    TOGETHER = 24.hours

    def call(id : String, revision : Int32) : PaymentRuns::ChangeResponse
      run = run(id, revision)
      Northstar.refuse("already_decided", "This payment does not wait to be released.") unless run.status.prepared?
      check_accounts(run)
      Northstar.refuse("same_approver", "You already released this. It needs a second person.") if run.releases.any? { |release| release.by == @actor_id }
      release = Decision.new(by: @actor_id, at: @now)
      @books.add_release(run.id, release)
      run = run.copy_with(releases: run.releases + [release])
      return finish("release_payments", run) if run.releases.size < 2 && second_needed?(run)
      pay_on = BankingDays.after(Dates.of(@now)) if run.way.file?
      released = finish("release_payments", run.copy_with(status: PaymentRunStatus::RELEASED, released_at: @now, pay_on: pay_on))
      @books.keep_payment_file(run, PaymentRuns::WriteFileService.new(@books, @now).call(run, pay_on)) if pay_on
      PlaidTransfers.hurry(@books.org_id) if run.way.plaid?
      released
    end

    # Where only one person may release payments, that person is enough.
    private def second_needed?(run : PaymentRun) : Bool
      return false if @books.people.count(&.approver?) < 2
      run.total + @books.released_alone(@actor_id, @now - TOGETHER, except: run.id) > @books.policy.dual_approval_above
    end
  end
end
