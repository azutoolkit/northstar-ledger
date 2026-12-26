module Northstar
  # The tax numbers of vendors, sealed, and who took them out of here.
  class Books
    def keep_tax_number(vendor : Vendor, number : String, by : String) : Nil
      delete_tax_number(vendor)
      Records::VendorTaxNumber.add(org_id, vendor_id: vendor.id, sealed: Sealed.seal(number, vendor.tax_purpose(org_id)), entered_by: by, entered_at: now)
      note_tax_change(vendor, by, removed: false)
    end

    def drop_tax_number(vendor : Vendor, by : String) : Nil
      return unless vendor.tax_number_last4
      delete_tax_number(vendor)
      note_tax_change(vendor, by, removed: true)
    end

    def tax_number(vendor : Vendor) : String?
      row = Records::VendorTaxNumber.of(org_id).query.select(:sealed).where(vendor_id: vendor.id).first(as: {sealed: String})
      row.try { |found| Sealed.open(found[:sealed], vendor.tax_purpose(org_id)) }
    end

    def add_tax_file(file : VendorTaxFile) : Nil
      Records::VendorTaxFile.add(org_id, year: file.year, vendors: file.vendors, made_by: file.made_by, made_at: file.made_at)
    end

    # The newest first.
    def tax_files(most : Int32) : Array(VendorTaxFile)
      Records::VendorTaxFile.of(org_id).order(id: :desc).limit(most).all(as: VendorTaxFile)
    end

    private def delete_tax_number(vendor : Vendor) : Nil
      Records::VendorTaxNumber.remove(org_id).where(vendor_id: vendor.id).commit
    end

    private def note_tax_change(vendor : Vendor, by : String, removed : Bool) : Nil
      Records::VendorTaxChange.add(org_id, vendor_id: vendor.id, removed: removed, changed_by: by, changed_at: now)
    end
  end
end
