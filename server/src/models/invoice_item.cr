module Northstar
  value InvoiceItem, description : String, quantity : Int32, unit_price : Cents do
    def total : Cents
      unit_price * quantity
    end
  end
end
