module Northstar
  # One company in the other software, and what of our books belongs there: every entry from `first_day` on, and the
  # opening balances if `opening` says so. `choices` are its accounts as they were at `read_at`.
  value Export, id : String, service : String, company_id : String, company_name : String, choices : Array(OutsideAccount),
    read_at : Time, first_day : Day?, opening : Bool, started_by : String?, started_at : Time?, revision : Int32 do
    # Which company there a connection is for. Whoever signs in at Xero may see several.
    def self.company_of(connection : Connection) : String
      return connection.place_id || connection.account_id if connection.service == "xero"
      [connection.account_id, connection.place_id].compact.join('/')
    end

    def self.result?(category : String) : Bool
      category.in?("Revenue", "Expense")
    end

    def self.name_of(connection : Connection) : String
      connection.places.find { |place| place.id == connection.place_id }.try(&.name) || connection.account_name
    end

    def choice(id : String?) : OutsideAccount?
      choices.find { |choice| choice.id == id } if id
    end
  end
end
