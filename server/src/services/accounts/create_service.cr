require "./naming"

module Northstar
  # Adds an account to the company's list.
  class Accounts::CreateService
    include CommandService
    include Accounts::Naming

    def call(code : String, name : String, purpose : AccountPurpose?) : Accounts::ChangeResponse
      check_owner
      check_code(code)
      check_purpose(code, purpose)
      account = Account.new(code: code, name: name(code, name), purpose: purpose)
      @books.add_account(account)
      Accounts::ChangeResponse.new(kind: "account_added", account: account)
    end

    private def check_code(code : String) : Nil
      Northstar.refuse("invalid_input", "An account number has 4 to 6 digits and does not start with 0.") unless Chart::CODE.matches?(code)
      @books.chart.find?(code).try { |taken| Northstar.refuse("invalid_input", "#{code} is #{taken.name} already.") }
    end

    private def check_purpose(code : String, purpose : AccountPurpose?) : Nil
      fits = case purpose
             when Nil       then true
             when .lasting? then Chart.category(code) == "Asset"
             else                Chart.category(code) == "Liability"
             end
      Northstar.refuse("invalid_input", "Only an asset can be kept for years, and only a liability can be a loan.") unless fits
    end
  end
end
