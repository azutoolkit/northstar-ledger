module Northstar
  # What everything that changes where a vendor is paid shares. These are not commands: a command keeps what it was sent,
  # and an account number must not be kept in the open.
  module VendorAccounts::Keeping
    def initialize(@member : Member)
    end

    private def change(vendor_id : String, & : Books, Vendor -> VendorAccount) : VendorAccounts::ChangeResponse
      Books.change(@member.org_id) do |books|
        # Asked again under the lock: they may have been removed, or made a viewer, meanwhile.
        still = books.people.any? { |person| person.id == @member.id && person.approver? }
        Northstar.refuse("not_allowed", "You can no longer change these books.") unless still
        vendor = books.vendor(vendor_id) || Northstar.refuse("not_found", "This vendor is not in these books.")
        VendorAccounts::ChangeResponse.new(account: yield books, vendor)
      end
    end

    # The bills of a vendor name the account their approvers looked at. Another one would get round them.
    private def check_against_bills(vendor : Vendor, last4 : String) : Nil
      return if vendor.bank_last4.empty? || vendor.bank_last4 == last4
      Northstar.refuse("bank_unverified", "The approved bills of #{vendor.name} name an account ending in #{vendor.bank_last4}. Approve a bill with the new one first.")
    end
  end
end
