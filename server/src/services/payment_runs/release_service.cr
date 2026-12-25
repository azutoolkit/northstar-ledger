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
      finish("release_payments", run.copy_with(
        status: PaymentRunStatus::RELEASED, released_at: @now, pay_on: run.way.file? ? BankingDays.after(Dates.of(@now)) : nil,
      ))
    end

    private def check_accounts(run : PaymentRun) : Nil
      run.items.select(&.open?).each do |item|
        vendor = @books.vendor(item.vendor_id) || raise "Vendor #{item.vendor_id} is missing"
        next if payable_account(vendor).try(&.id) == item.account_id
        Northstar.refuse("bank_unverified", "The bank details of #{vendor.name} changed since. Cancel this payment and prepare it again.")
      end
    end

    # Where only one person may release payments, that person is enough.
    private def second_needed?(run : PaymentRun) : Bool
      return false if @books.people.count(&.approver?) < 2
      run.total + @books.released_alone(@actor_id, @now - TOGETHER, except: run.id) > @books.policy.dual_approval_above
    end
  end
end
