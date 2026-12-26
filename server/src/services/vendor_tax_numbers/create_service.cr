require "./keeping"

module Northstar
  # Keeps the number a vendor wrote on their W-9, in place of an earlier one.
  class VendorTaxNumbers::CreateService
    include VendorTaxNumbers::Keeping

    def call(vendor_id : String, typed : String, kind : TaxNumberKind) : VendorTaxNumbers::ChangeResponse
      number = typed.gsub(/[\s-]/, "")
      Northstar.refuse("invalid_input", "This is not a tax number of #{kind.person? ? "a person" : "a business"}. It has 9 digits.") unless VendorTaxNumbers.possible?(number, kind)
      change(vendor_id) do |books, vendor|
        Northstar.refuse("wrong_state", "Choose first which form this vendor gets.") unless vendor.gets_form?
        books.keep_tax_number(vendor, number, by: @member.id)
        vendor.copy_with(tax_number_kind: kind, tax_number_last4: number[-4..])
      end
    end
  end
end
