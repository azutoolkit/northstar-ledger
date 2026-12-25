require "crypto/subtle"
require "./keeping"

module Northstar
  # Confirms where a vendor is paid. Whoever confirms has called the vendor and types the numbers they were told: comparing
  # digits on a screen is done without looking.
  class VendorAccounts::ConfirmService
    include VendorAccounts::Keeping

    TRIES = 5

    def call(vendor_id : String, account_id : String, routing : String, number : String) : VendorAccounts::ChangeResponse
      # Counted before the books are opened, because a refusal takes back everything written in them.
      Attempts.count("vendor-account", "#{@member.org_id}/#{account_id}", TRIES)
      change(vendor_id) do |books, vendor|
        account = books.vendor_account(vendor.id, VendorAccountStatus::WAITING)
        Northstar.refuse("stale", "These bank details changed while you were looking. Look at them again.") unless account && account.id == account_id
        check_who(books, account)
        check_against_bills(vendor, account.last4)
        entered = books.numbers_of(account)
        unless same?(entered.routing, routing) & same?(entered.number, number)
          Northstar.refuse("wrong_number", "These are not the numbers that were entered. Ask the vendor again, on a number you know.")
        end
        books.vendor_account(vendor.id, VendorAccountStatus::CONFIRMED).try { |before| books.replace_vendor_account(before) }
        confirmed = account.copy_with(status: VendorAccountStatus::CONFIRMED, confirmed_by: @member.id, confirmed_at: books.now)
        books.confirm_vendor_account(confirmed)
        confirmed
      end
    end

    private def same?(entered : String, told : String) : Bool
      Crypto::Subtle.constant_time_compare(entered, told.gsub(/[\s-]/, ""))
    end

    # As with a changed account on a bill: where only one person may approve, that person is enough.
    private def check_who(books : Books, account : VendorAccount) : Nil
      return if account.entered_by != @member.id || books.people.count(&.approver?) < 2
      Northstar.refuse("same_approver", "Somebody else has to confirm bank details you entered.")
    end
  end
end
