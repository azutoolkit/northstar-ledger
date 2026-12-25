module Northstar
  # One account of the chart. `contra?` accounts count against their category, so their normal side is the other one.
  record Account, code : String, name : String, category : String, contra : Bool = false do
    def normal_side : String
      debit = category.in?("Asset", "Expense")
      debit ^ contra ? "debit" : "credit"
    end
  end

  # The chart every organization starts with. `src/ledger/accounts.ts` in the interface lists the same accounts.
  module Chart
    ACCOUNTS = [
      Account.new("1010", "Cash", "Asset"),
      Account.new("1015", "Money at Plaid", "Asset"),
      Account.new("1020", "Accounts Receivable", "Asset"),
      Account.new("1025", "Allowance for Bad Debt", "Asset", contra: true),
      Account.new("1030", "AR Clearing", "Asset"),
      Account.new("1040", "Inventory", "Asset"),
      Account.new("1050", "Prepaid Expenses", "Asset"),
      Account.new("1510", "Equipment", "Asset"),
      Account.new("1520", "Accumulated Depreciation", "Asset", contra: true),
      Account.new("2010", "Accounts Payable", "Liability"),
      Account.new("2020", "AP Clearing", "Liability"),
      Account.new("2030", "Credit Cards", "Liability"),
      Account.new("2100", "Sales Tax Payable", "Liability"),
      Account.new("2200", "Payroll Liabilities", "Liability"),
      Account.new("2500", "Loans", "Liability"),
      Account.new("3010", "Owner's Equity", "Equity"),
      Account.new("3020", "Retained Earnings", "Equity"),
      Account.new("4010", "Sales Revenue", "Revenue"),
      Account.new("4020", "Sales Returns", "Revenue", contra: true),
      Account.new("5010", "Software", "Expense"),
      Account.new("5020", "Rent", "Expense"),
      Account.new("5030", "Merchant Fees", "Expense"),
      Account.new("5040", "Professional Services", "Expense"),
      Account.new("5050", "Office & Packaging", "Expense"),
      Account.new("5060", "Utilities", "Expense"),
      Account.new("5070", "Marketing", "Expense"),
      Account.new("5080", "Repairs & Maintenance", "Expense"),
      Account.new("5090", "Freight", "Expense"),
      Account.new("5100", "Bank Fees", "Expense"),
    ]

    BY_CODE = ACCOUNTS.index_by(&.code)
    # What a month's result is made of.
    RESULT = ACCOUNTS.select(&.category.in?("Revenue", "Expense")).map(&.code)

    def self.find(code : String) : Account
      BY_CODE[code]? || Northstar.refuse("invalid_input", "There is no account #{code}.")
    end

    # Where a vendor bill may be charged. Control accounts are left out: they must agree with their documents.
    def self.billable?(code : String) : Bool
      find(code).category == "Expense" || code.in?("1040", "1510")
    end

    # What only its documents may move.
    def self.control?(code : String) : Bool
      code.in?("1010", "1015", "1020", "1030", "2010", "2020")
    end

    # Where a bank line without a document may go: what is owed besides bills is paid straight from the bank.
    def self.direct?(code : String) : Bool
      find(code).category == "Expense" || code.in?("4010", "3010", "2030", "2100", "2200", "2500")
    end
  end
end
