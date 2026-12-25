module Northstar
  # One account of a company. A retired one can no longer be chosen, and what was booked to it stays.
  value Account, code : String, name : String, purpose : AccountPurpose? = nil, retired : Bool? = nil do
    def category : String
      Chart.category(code)
    end

    def normal_side : String
      Chart.debit_normal?(code) ? "debit" : "credit"
    end
  end
end
