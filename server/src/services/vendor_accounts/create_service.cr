require "./keeping"

module Northstar
  # Writes down where a vendor wants to be paid. Nothing is paid there before somebody has confirmed it, and until then the
  # account before it stays in use.
  class VendorAccounts::CreateService
    include VendorAccounts::Keeping

    LONGEST_HOLDER = 100

    def call(vendor_id : String, holder : String, numbers : BankAccount, business : Bool) : VendorAccounts::ChangeResponse
      name = Names.clean(holder, LONGEST_HOLDER) || Northstar.refuse("invalid_input", "Write the name on the account, without a link.")
      Northstar.refuse("invalid_input", "Write the name on the account in Latin letters, as banks do.") if BankFileWriter.plain(name).empty?
      Northstar.refuse("invalid_input", "This is not the routing number of a bank in the United States.") unless BankAccount.routing?(numbers.routing)
      Northstar.refuse("invalid_input", "An account number has 4 to 17 digits.") unless BankAccount.number?(numbers.number)
      change(vendor_id) do |books, vendor|
        check_against_bills(vendor, numbers.last4)
        books.vendor_account(vendor.id, VendorAccountStatus::WAITING).try { |waiting| books.replace_vendor_account(waiting) }
        account = VendorAccount.new(
          id: "va-#{Random::Secure.hex(8)}", vendor_id: vendor.id, holder: name, last4: numbers.last4, kind: numbers.kind, business: business,
          status: VendorAccountStatus::WAITING, entered_by: @member.id, entered_at: books.now, confirmed_by: nil, confirmed_at: nil,
        )
        books.add_vendor_account(account, numbers)
        account
      end
    end
  end
end
