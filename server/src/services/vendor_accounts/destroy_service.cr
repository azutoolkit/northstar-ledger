require "./keeping"

module Northstar
  # Stops paying a vendor at an account. One person is enough for that, because nothing is paid through it.
  class VendorAccounts::DestroyService
    include VendorAccounts::Keeping

    def call(vendor_id : String, account_id : String) : VendorAccounts::ChangeResponse
      change(vendor_id) do |books, vendor|
        account = books.vendor_accounts.find { |found| found.id == account_id && found.vendor_id == vendor.id }
        Northstar.refuse("not_found", "These bank details are not in use.") unless account
        books.replace_vendor_account(account)
        account.copy_with(status: VendorAccountStatus::REPLACED)
      end
    end
  end
end
