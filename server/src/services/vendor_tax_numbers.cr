module Northstar
  # The numbers the IRS knows people and businesses by.
  module VendorTaxNumbers
    extend self

    # What nobody can have: the parts of a person's number are never all zeros, and 666 is not given out. One that starts
    # with 9 is for people without a social security number.
    PERSON   = /\A(?!000|666)[0-9]{3}(?!00)[0-9]{2}(?!0000)[0-9]{4}\z/
    BUSINESS = /\A(?!00)[0-9]{9}\z/

    def possible?(number : String, kind : TaxNumberKind) : Bool
      number.matches?(kind.person? ? PERSON : BUSINESS)
    end

    # As it stands on a form.
    def written(number : String, kind : TaxNumberKind) : String
      kind.person? ? "#{number[0, 3]}-#{number[3, 2]}-#{number[5..]}" : "#{number[0, 2]}-#{number[2..]}"
    end
  end
end
