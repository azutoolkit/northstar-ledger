module Northstar
  # The accounts of one company, by number. `src/ledger/accounts.ts` in the interface has the same rules.
  class Chart
    include Enumerable(Account)

    # What every company starts with. The rules name these by their numbers.
    SYSTEM = [
      Account.new(code: "1010", name: "Cash"),
      Account.new(code: "1015", name: "Money at Plaid"),
      Account.new(code: "1020", name: "Accounts Receivable"),
      Account.new(code: "1025", name: "Allowance for Bad Debt"),
      Account.new(code: "1030", name: "AR Clearing"),
      Account.new(code: "1040", name: "Inventory"),
      Account.new(code: "1050", name: "Prepaid Expenses"),
      Account.new(code: "1510", name: "Equipment", purpose: AccountPurpose::LASTING),
      Account.new(code: "1520", name: "Accumulated Depreciation"),
      Account.new(code: "2010", name: "Accounts Payable"),
      Account.new(code: "2020", name: "AP Clearing"),
      Account.new(code: "2030", name: "Credit Cards"),
      Account.new(code: "2100", name: "Sales Tax Payable"),
      Account.new(code: "2200", name: "Payroll Liabilities"),
      Account.new(code: "2300", name: "Customer Deposits"),
      Account.new(code: "2500", name: "Loans", purpose: AccountPurpose::LOAN),
      Account.new(code: "3010", name: "Owner's Equity"),
      Account.new(code: "3020", name: "Retained Earnings"),
      Account.new(code: "4010", name: "Sales Revenue"),
      Account.new(code: "4020", name: "Sales Returns"),
      Account.new(code: "5010", name: "Software"),
      Account.new(code: "5020", name: "Rent"),
      Account.new(code: "5030", name: "Merchant Fees"),
      Account.new(code: "5040", name: "Professional Services"),
      Account.new(code: "5050", name: "Office & Packaging"),
      Account.new(code: "5060", name: "Utilities"),
      Account.new(code: "5070", name: "Marketing"),
      Account.new(code: "5080", name: "Repairs & Maintenance"),
      Account.new(code: "5090", name: "Freight"),
      Account.new(code: "5100", name: "Bank Fees"),
    ]

    SYSTEM_CODES = SYSTEM.map(&.code).to_set
    # They count against their category, so their normal side is the other one.
    CONTRA = {"1025", "1520", "4020"}
    # The rules post to these by themselves, so a company cannot do without them.
    NEEDED = {"1010", "1015", "1020", "1025", "1030", "2010", "2020", "2100", "2300", "4010", "4020", "5030", "5050"}
    # What only its documents may move.
    CONTROL = {"1010", "1015", "1020", "1030", "2010", "2020", "2300"}
    CODE    = /\A[1-9][0-9]{3,5}\z/

    # The number says what an account is, so no statement of the past can change when a chart does.
    def self.category(code : String) : String
      case code[0]
      when '1' then "Asset"
      when '2' then "Liability"
      when '3' then "Equity"
      when '4' then "Revenue"
      else          "Expense"
      end
    end

    def self.debit_normal?(code : String) : Bool
      category(code).in?("Asset", "Expense") != code.in?(CONTRA)
    end

    # What a year's result is made of. The others stand in the balance sheet.
    def self.result?(code : String) : Bool
      category(code).in?("Revenue", "Expense")
    end

    # Whether the company added it.
    def self.own?(code : String) : Bool
      !code.in?(SYSTEM_CODES)
    end

    def self.control?(code : String) : Bool
      code.in?(CONTROL)
    end

    def initialize(@accounts : Array(Account))
    end

    def each(& : Account ->) : Nil
      @accounts.each { |account| yield account }
    end

    def find?(code : String) : Account?
      @accounts.find { |account| account.code == code }
    end

    # One that was removed since is called by its number.
    def name(code : String) : String
      find?(code).try(&.name) || code
    end

    # The account, if it may still be chosen.
    def open(code : String) : Account
      account = find?(code) || Northstar.refuse("invalid_input", "There is no account #{code}.")
      Northstar.refuse("invalid_input", "#{account.name} is retired. Choose another account.") if account.retired
      account
    end

    # Where a vendor bill may be charged. Control accounts are left out: they must agree with their documents.
    def billable : Array(Account)
      @accounts.select { |account| !account.retired && billable_code?(account.code) }
    end

    def billable?(code : String) : Bool
      billable.any? { |account| account.code == code }
    end

    # Where money without a document may go: what is owed besides bills is paid straight from the bank.
    def check_direct(code : String) : Nil
      account = open(code)
      Northstar.refuse("invalid_input", "#{account.name} only changes through its own documents.") unless direct_code?(code)
    end

    # What an invoice may be for. Returns have an account of their own.
    def check_revenue(code : String) : Nil
      account = open(code)
      Northstar.refuse("invalid_input", "An invoice cannot be for #{account.name}.") if account.category != "Revenue" || code == "4020"
    end

    private def billable_code?(code : String) : Bool
      category = Chart.category(code)
      category == "Expense" || code.in?("1040", "1510") || (category == "Asset" && Chart.own?(code))
    end

    private def direct_code?(code : String) : Bool
      category = Chart.category(code)
      category == "Expense" || code.in?("4010", "3010", "2030", "2100", "2200", "2500") || (category != "Asset" && Chart.own?(code))
    end
  end
end
