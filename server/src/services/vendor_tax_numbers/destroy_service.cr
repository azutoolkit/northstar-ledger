require "./keeping"

module Northstar
  # Forgets a vendor's tax number.
  class VendorTaxNumbers::DestroyService
    include VendorTaxNumbers::Keeping

    def call(vendor_id : String) : VendorTaxNumbers::ChangeResponse
      change(vendor_id) do |books, vendor|
        books.drop_tax_number(vendor, by: @member.id)
        vendor.copy_with(tax_number_kind: nil, tax_number_last4: nil)
      end
    end
  end
end
