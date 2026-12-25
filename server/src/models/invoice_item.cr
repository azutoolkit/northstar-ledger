module Northstar
  value InvoiceItem, description : String, quantity : Int32, unit_price : Cents, account : String? = nil do
    # What an item is when it does not say so.
    USUAL = "4010"

    def total : Cents
      unit_price * quantity
    end
  end
end
