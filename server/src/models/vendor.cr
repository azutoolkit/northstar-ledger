module Northstar
  # Which form a vendor gets at the end of a year. Nil while nobody has decided.
  enum TaxForm
    NONE
    # 1099-NEC
    SERVICES
    # 1099-MISC
    RENT
  end

  enum TaxNumberKind
    BUSINESS
    PERSON
  end

  # A vendor's bank account was another one before this bill.
  # `undone`: a vendor's first account, taken back since.
  value BankChange, from : String, proposal_id : String, undone : Bool? = nil

  # `bank_changes` are those that were undone and matter still, then those that stand, the newest last. Of a tax number only
  # the last digits are here: `VendorTaxNumbers` keeps the rest sealed.
  value Vendor, id : String, name : String, bank_last4 : String, bank_changes : Array(BankChange) = [] of Northstar::BankChange,
    terms_days : Int32? = nil, email : String? = nil, phone : String? = nil, address : String? = nil, tax_form : TaxForm? = nil,
    legal_name : String? = nil, tax_number_kind : TaxNumberKind? = nil, tax_number_last4 : String? = nil do
    def gets_form? : Bool
      tax_form.try { |form| !form.none? } || false
    end

    # What the number is sealed for, so that of one vendor never opens for another.
    def tax_purpose(org_id : Int64) : String
      "vendor-tax/#{org_id}/#{id}"
    end
  end
end
