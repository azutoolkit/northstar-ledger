require "./terms"

module Northstar
  # Decides which form a vendor gets at the end of a year, and under which name.
  class Vendors::UpdateTaxService
    include CommandService

    def call(id : String, form : TaxForm?, legal_name : String?) : Vendors::ChangeResponse
      known = @books.vendor(id) || Northstar.refuse("not_found", "This vendor is not in these books.")
      vendor = known.copy_with(tax_form: form, legal_name: name(legal_name))
      vendor = without_number(vendor) unless vendor.gets_form?
      @books.save_vendor(vendor)
      Vendors::ChangeResponse.new(vendor: vendor)
    end

    # Without a form there is no reason to keep it.
    private def without_number(vendor : Vendor) : Vendor
      @books.drop_tax_number(vendor, by: @actor_id)
      vendor.copy_with(tax_number_kind: nil, tax_number_last4: nil)
    end

    private def name(typed : String?) : String?
      return if typed.nil? || typed.blank?
      Names.line(typed, Vendors::Terms::LONGEST_NAME) || Northstar.refuse("invalid_input", "A legal name has up to #{Vendors::Terms::LONGEST_NAME} characters.")
    end
  end
end
