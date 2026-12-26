module Northstar
  # What may be written down about a vendor. `src/ledger/vendors.ts` in the interface has the same rules.
  module Vendors::Terms
    LONGEST_NAME  = 200
    LONGEST_PHONE =  40

    private def described(vendor : Vendor, terms_days : Int32?, email : String?, phone : String?, address : String?) : Vendor
      Northstar.refuse("invalid_input", "Bills are due after 0 to 365 days.") if terms_days && !terms_days.in?(0..365)
      vendor.copy_with(terms_days: terms_days, email: email(email), phone: phone(phone), address: Contact.address(address))
    end

    private def email(typed : String?) : String?
      email = typed.try(&.strip.downcase).presence
      Northstar.refuse("invalid_input", "This is not an email address.") if email && !Contact.email?(email)
      email
    end

    private def phone(typed : String?) : String?
      return if typed.nil? || typed.blank?
      phone = Names.line(typed, LONGEST_PHONE)
      phone if phone && phone.matches?(/[0-9]/) || Northstar.refuse("invalid_input", "This is not a phone number.")
    end
  end
end
