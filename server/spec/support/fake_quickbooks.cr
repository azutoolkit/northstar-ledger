require "./fake_ledger"

module Northstar::Specs
  class FakeQuickBooks < FakeLedger
    @answers = {} of String => {Int32, JSON::Any}

    def service : String
      "quickbooks"
    end

    def standard : Array(Kept)
      [
        Kept.new("35", "Checking", "Bank", ""), Kept.new("84", "Accounts Receivable (A/R)", "Accounts Receivable", ""), Kept.new("33", "Accounts Payable (A/P)", "Accounts Payable", ""),
        Kept.new("79", "Sales", "Income", ""), Kept.new("8", "Office Expenses:Rent or Lease", "Expense", ""), Kept.new("81", "Inventory Asset", "Other Current Asset", ""),
      ]
    end

    CLASSES = {"Bank" => "Asset", "Accounts Receivable" => "Asset", "Other Current Asset" => "Asset", "Fixed Asset" => "Asset", "Accounts Payable" => "Liability",
               "Credit Card" => "Liability", "Other Current Liability" => "Liability", "Long Term Liability" => "Liability", "Equity" => "Equity", "Income" => "Revenue", "Expense" => "Expense"}

    def answer(asked : Asked) : {Int32, JSON::Any}
      return token(asked) if asked.path == "/oauth2/v1/tokens/bearer"
      return say(200, {} of String => String) if asked.path == "/v2/oauth2/tokens/revoke"
      return say(401, {fault: {type: "AUTHENTICATION", error: [{message: "Token expired", code: "3200"}]}}) if @access.empty? || bearer(asked) != @access
      return say(403, {fault: {type: "AuthorizationFault"}}) unless asked.path.starts_with?("/v3/company/#{company}/")
      if @busy > 0
        @busy -= 1
        headers["Retry-After"] = "90"
        return say(429, {} of String => String)
      end
      case asked.path.split('/', 5).last
      when "companyinfo/#{company}" then say(200, {CompanyInfo: {CompanyName: "Marsh Coffee", Country: "US"}})
      when "query"                  then query(asked.query["query"])
      when "account"                then create(asked.json)
      when "journalentry"           then journal_entry(asked)
      else                               say(404, {} of String => String)
      end
    end

    private def app_id : String
      "qb-spec"
    end

    private def query(text : String) : {Int32, JSON::Any}
      case text
      when "select * from Preferences"   then say(200, {QueryResponse: {Preferences: [{CurrencyPrefs: {HomeCurrency: {value: currency}}}]}})
      when /\Aselect \* from Account wh/ then say(200, {QueryResponse: {Account: accounts.map { |one| shown(one) }}})
      when /DocNumber = '(NS-\d+)'\z/
        found = journal.select { |one| one.text == $1 }.map { |one| {Id: one.id, DocNumber: one.text, PrivateNote: "Beans #{one.mark}"} }
        say(200, {QueryResponse: found.empty? ? {} of String => String : {JournalEntry: found}})
      else fault("Error parsing query")
      end
    end

    private def shown(one : Kept)
      {Id: one.id, Name: one.name.split(':').last, FullyQualifiedName: one.name, AccountType: one.kind, Classification: CLASSES[one.kind], Active: true, CurrencyRef: {value: "USD"}}
    end

    private def create(asked : JSON::Any) : {Int32, JSON::Any}
      return fault("Duplicate Name Exists Error") if accounts.any? { |one| one.name == asked["Name"] }
      say(200, {Account: shown(add(asked["Name"].as_s, asked["AccountType"].as_s))})
    end

    # The same request gets the same answer, whatever it was.
    private def journal_entry(asked : Asked) : {Int32, JSON::Any}
      request = asked.query["requestid"]
      raise "A request id has 50 characters at most" if request.size > 50
      if known = @answers[request]?
        return known
      end
      sent = asked.json
      raise "A number has 21 characters at most" if sent["DocNumber"].as_s.size > 21
      lines = sent["Line"].as_a.map do |line|
        detail = line["JournalEntryLineDetail"]
        {detail["AccountRef"]["value"].as_s, cents(line["Amount"]) * (detail["PostingType"] == "Debit" ? 1 : -1)}
      end
      case booked = book(sent["PrivateNote"].as_s.split(' ').last, sent["TxnDate"].as_s, lines, sent["DocNumber"].as_s)
      in FakeLedger::Booked then @answers[request] = say(200, {JournalEntry: {Id: booked.id}})
      in String             then @answers[request] = fault(booked)
      in Nil                then say(503, {} of String => String)
      end
    end

    private def fault(message : String) : {Int32, JSON::Any}
      say(400, {Fault: {Error: [{Message: "A business validation error has occurred while processing your request", Detail: message, code: "6000"}], type: "ValidationFault"}})
    end
  end
end
