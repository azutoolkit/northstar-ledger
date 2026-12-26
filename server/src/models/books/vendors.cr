module Northstar
  # Who sends bills.
  class Books
    def vendor(id : String) : Vendor?
      Records::Vendor.of(org_id).where(id: id).first(as: Vendor)
    end

    def vendors : Array(Vendor)
      Records::Vendor.of(org_id).order(position: :asc).all(as: Vendor)
    end

    # The vendor a bill with this name is from.
    def vendor_named(name : String) : Vendor?
      known = Names::Directory(Vendor).new
      vendors.each { |vendor| known.add(vendor.name, vendor) }
      known.find(name)
    end

    def add_vendor(vendor : Vendor) : Nil
      Records::Vendor.add(
        org_id, id: vendor.id, name: vendor.name, bank_last4: vendor.bank_last4, terms_days: vendor.terms_days, email: vendor.email,
        phone: vendor.phone, address: vendor.address, tax_form: vendor.tax_form.try(&.to_s), legal_name: vendor.legal_name,
        tax_number_kind: vendor.tax_number_kind.try(&.to_s), tax_number_last4: vendor.tax_number_last4,
      )
    end

    # Everything but the name and the bank details, which only bills change.
    def save_vendor(vendor : Vendor) : Nil
      Records::Vendor.change(org_id).where(id: vendor.id).set(
        terms_days: vendor.terms_days, email: vendor.email, phone: vendor.phone, address: vendor.address, tax_form: vendor.tax_form.try(&.to_s),
        legal_name: vendor.legal_name, tax_number_kind: vendor.tax_number_kind.try(&.to_s), tax_number_last4: vendor.tax_number_last4,
      ).commit
    end

    def change_bank(vendor : Vendor) : Nil
      Records::Vendor.change(org_id).where(id: vendor.id).set(bank_last4: vendor.bank_last4, bank_changes: json(vendor.bank_changes)).commit
    end
  end
end
