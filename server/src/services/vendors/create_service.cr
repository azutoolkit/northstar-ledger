require "./terms"

module Northstar
  # Adds a vendor before their first bill. The account on that bill has to be confirmed, like any changed one.
  class Vendors::CreateService
    include CommandService
    include Vendors::Terms

    ID = /\A[A-Za-z0-9-]{1,64}\z/

    def call(typed : Vendor) : Vendors::ChangeResponse
      Northstar.refuse("invalid_input", "This vendor cannot be added again.") if !ID.matches?(typed.id) || @books.vendor(typed.id)
      name = Names.clean(typed.name, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give the vendor a name, without a link.")
      # Their next bill would be put with the one that is there.
      @books.vendor_named(name).try { |known| Northstar.refuse("invalid_input", "#{known.name} is a vendor already.") }
      vendor = described(Vendor.new(id: typed.id, name: name, bank_last4: ""), typed.terms_days, typed.email, typed.phone, typed.address)
      @books.add_vendor(vendor)
      Vendors::ChangeResponse.new(vendor: vendor, kind: "vendor_added")
    end
  end
end
