module Northstar
  # The tax numbers of vendors, sealed, and who took them out of here.
  class Books
    def keep_tax_number(vendor : Vendor, number : String, by : String) : Nil
      drop_tax_number(vendor)
      DATABASE.insert.into(:vendor_tax_numbers)
        .values(org_id: org_id, vendor_id: vendor.id, sealed: Sealed.seal(number, vendor.tax_purpose(org_id)), entered_by: by, entered_at: now).commit
    end

    def drop_tax_number(vendor : Vendor) : Nil
      DATABASE.delete.from(:vendor_tax_numbers).where(org_id: org_id, vendor_id: vendor.id).commit
    end

    def tax_number(vendor : Vendor) : String?
      row = rows(:vendor_tax_numbers).select(:sealed).where(vendor_id: vendor.id).first(as: {sealed: String})
      row.try { |found| Sealed.open(found[:sealed], vendor.tax_purpose(org_id)) }
    end

    def add_tax_file(file : VendorTaxFile) : Nil
      DATABASE.insert.into(:vendor_tax_files).values(org_id: org_id, year: file.year, vendors: file.vendors, made_by: file.made_by, made_at: file.made_at).commit
    end

    # The newest first.
    def tax_files(most : Int32) : Array(VendorTaxFile)
      rows(:vendor_tax_files).order(id: :desc).limit(most).all(as: VendorTaxFile)
    end
  end
end
