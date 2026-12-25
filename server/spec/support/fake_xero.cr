require "./fake_ledger"

module Northstar::Specs
  class FakeXero < FakeLedger
    # Companies somebody allowed: tenant, name and currency. Without any, there is one of the company here.
    getter tenants = [] of {String, String, String}
    property person = "user-1"

    def begin : Nil
      super
      @tenants.clear
      @tenants << {"tenant-#{company}", "Marsh Coffee", "USD"}
      @person = "user-1"
    end

    def service : String
      "xero"
    end

    def standard : Array(Kept)
      [
        Kept.new("acc-090", "Business Checking", "BANK", "090"), Kept.new("acc-610", "Accounts Receivable", "CURRENT", "610"), Kept.new("acc-800", "Accounts Payable", "CURRLIAB", "800"),
        Kept.new("acc-960", "Retained Earnings", "EQUITY", "960"), Kept.new("acc-200", "Sales", "REVENUE", "200"), Kept.new("acc-469", "Rent", "OVERHEADS", "469"),
        Kept.new("acc-999", "Without a code", "EXPENSE", ""),
      ]
    end

    SYSTEM  = {"acc-610" => "DEBTORS", "acc-800" => "CREDITORS", "acc-960" => "RETAINEDEARNINGS"}
    CLASSES = {"BANK" => "ASSET", "CURRENT" => "ASSET", "FIXED" => "ASSET", "CURRLIAB" => "LIABILITY", "TERMLIAB" => "LIABILITY", "EQUITY" => "EQUITY",
               "REVENUE" => "REVENUE", "EXPENSE" => "EXPENSE", "OVERHEADS" => "EXPENSE"}

    def rename(id : String, code : String) : Nil
      index = accounts.index! { |one| one.id == id }
      accounts[index] = accounts[index].copy_with(code: code)
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      return token(asked) if asked.path == "/connect/token"
      return say(200, {} of String => String) if asked.path == "/connect/revocation"
      return say(401, {Title: "Unauthorized"}) if @access.empty? || bearer(asked) != @access
      if @busy > 0
        @busy -= 1
        headers["Retry-After"] = "90"
        return say(429, {} of String => String)
      end
      return say(200, tenants.map { |id, name, _| {id: "c-#{id}", tenantId: id, tenantType: "ORGANISATION", tenantName: name} }) if asked.path == "/connections"
      about(asked)
    end

    # What is asked about one company.
    private def about(asked : Asked) : {Int32, JSON::Any}
      tenant = tenants.find { |id, _, _| id == asked.headers["xero-tenant-id"]? } || return say(403, {Title: "Forbidden"})
      case {asked.method, asked.path.split('/').last}
      when {"GET", "Organisation"}   then say(200, {Organisations: [{Name: tenant[1], BaseCurrency: tenant[2]}]})
      when {"GET", "Accounts"}       then say(200, {Accounts: accounts.map { |one| shown(one) }})
      when {"PUT", "Accounts"}       then create(asked.json)
      when {"GET", "ManualJournals"} then find(asked.query["where"])
      when {"PUT", "ManualJournals"} then journal_entry(asked.json)
      else                                say(404, {} of String => String)
      end
    end

    private def app_id : String
      "xero-spec"
    end

    private def new_access : String
      ["{}", {xero_userid: person, n: Random::Secure.hex(4)}.to_json, "signature"].map { |part| Base64.urlsafe_encode(part, padding: false) }.join('.')
    end

    private def shown(one : Kept)
      {AccountID: one.id, Code: one.code, Name: one.name, Type: one.kind, Class: CLASSES[one.kind], Status: "ACTIVE", SystemAccount: SYSTEM[one.id]? || ""}
    end

    private def create(asked : JSON::Any) : {Int32, JSON::Any}
      return invalid("Please enter a unique Name.") if accounts.any? { |one| one.name == asked["Name"] }
      say(200, {Accounts: [shown(add(asked["Name"].as_s, asked["Type"].as_s, asked["Code"].as_s))]})
    end

    private def find(where : String) : {Int32, JSON::Any}
      wanted = where.match(/\ANarration=="([^"]+)"\z/).try(&.[1])
      say(200, {ManualJournals: journal.select(&.mark.==(wanted)).map { |one| {ManualJournalID: one.id, Narration: one.mark} }})
    end

    private def journal_entry(sent : JSON::Any) : {Int32, JSON::Any}
      return invalid("A journal is posted here") unless sent["Status"] == "POSTED" && sent["LineAmountTypes"] == "NoTax"
      lines = sent["JournalLines"].as_a.map do |line|
        account = accounts.find { |one| one.code == line["AccountCode"] } || return invalid("Account code '#{line["AccountCode"]}' is not a valid code for this document.")
        return invalid("#{account.name} is a system account") if SYSTEM.has_key?(account.id) || account.kind == "BANK"
        {account.id, cents(line["LineAmount"])}
      end
      case booked = book(sent["Narration"].as_s, sent["Date"].as_s, lines, sent["Narration"].as_s.split(' ')[1])
      in FakeLedger::Booked then say(200, {ManualJournals: [{ManualJournalID: booked.id}]})
      in String             then invalid(booked)
      in Nil                then say(503, {} of String => String)
      end
    end

    private def invalid(message : String) : {Int32, JSON::Any}
      say(400, {ErrorNumber: 10, Type: "ValidationException", Message: "A validation exception occurred", Elements: [{ValidationErrors: [{Message: message}]}]})
    end
  end
end
