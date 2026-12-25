module Northstar
  # An account in the other software. `category` is one of ours, and `barred` says why our entries cannot go there.
  value OutsideAccount, id : String, name : String, code : String? = nil, category : String, barred : String? = nil do
    # What stands in the balance sheet here has to stand in the balance sheet there, or the year's result differs.
    def fits?(account : Account) : Bool
      barred.nil? && Export.result?(category) == Export.result?(account.category)
    end
  end
end
