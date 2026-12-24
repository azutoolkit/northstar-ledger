module Northstar
  # Who sends bills.
  class Books
    def vendor(id : String) : Vendor?
      rows(:vendors).where(id: id).first(as: Vendor)
    end

    def vendors : Array(Vendor)
      ordered(:vendors).all(as: Vendor)
    end

    def add_vendor(vendor : Vendor) : Nil
      DATABASE.insert.into(:vendors).values(org_id: org_id, id: vendor.id, name: vendor.name, bank_last4: vendor.bank_last4).commit
    end

    def change_bank(vendor : Vendor) : Nil
      update(:vendors, vendor.id).set(bank_last4: vendor.bank_last4, bank_changes: json(vendor.bank_changes)).commit
    end
  end
end
