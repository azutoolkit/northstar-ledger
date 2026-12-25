require "./client"
require "./accounting_provider"

module Northstar
  # QuickBooks Online, through the app of whoever runs Northstar.
  class Connections::QuickBooks < Connections::AccountingProvider
    ALLOW   = "https://appcenter.intuit.com/connect/oauth2"
    TOKENS  = "https://oauth.platform.intuit.com"
    LEAVING = "https://developer.api.intuit.com"
    URL     = "https://quickbooks.api.intuit.com"
    SANDBOX = "https://sandbox-quickbooks.api.intuit.com"
    SCOPE   = "com.intuit.quickbooks.accounting"
    # The version of the answers this was written for.
    MINOR_VERSION = "75"
    # A token lasts an hour.
    RENEWAL    = 50.minutes
    PAGE       = 1_000
    MOST_PAGES =    20
    # Every line there needs a customer or a vendor, and ours have none.
    OWN_CONTROL = {"Accounts Receivable" => "Its lines need a customer in QuickBooks", "Accounts Payable" => "Its lines need a vendor in QuickBooks"}
    MAX_NOTE    = 900

    # `realm` is the company at Intuit.
    record Keys, access : String, renewal : String, realm : String do
      include JSON::Serializable
    end

    record App, id : String, secret : String

    def self.app? : App?
      id, secret = Azu::Env.fetch?("QUICKBOOKS_APP_ID"), Azu::Env.fetch?("QUICKBOOKS_APP_SECRET")
      App.new(id, secret) if id && secret
    end

    # Where the browser comes back to. Intuit has to know the same address.
    def self.back : String
      "#{Letters.address}/connect"
    end

    def self.address(state : String) : String
      query = URI::Params.encode({client_id: app.id, response_type: "code", scope: SCOPE, redirect_uri: back, state: state})
      "#{Connections.stand_in("quickbooks").try { |url| "#{url}/connect/oauth2" } || ALLOW}?#{query}"
    end

    # What a code that came back is good for.
    def self.keys_for(code : String, realm : String) : Keys
      raise Locked.new("QuickBooks did not say which company this is. Connect it again.") unless realm.matches?(/\A[0-9]{1,30}\z/)
      keys({grant_type: "authorization_code", code: code, redirect_uri: back}, realm, "QuickBooks did not accept the answer. Connect it again.")
    end

    def self.renewed(keys : Keys) : Keys
      keys({grant_type: "refresh_token", refresh_token: keys.renewal}, keys.realm, "QuickBooks does not let Northstar in any more. Connect it again.")
    end

    private def self.keys(asked, realm : String, otherwise : String) : Keys
      headers = authorized.merge!({"Content-Type" => "application/x-www-form-urlencoded"})
      answer = client(TOKENS).ask("POST", "/oauth2/v1/tokens/bearer", headers, URI::Params.encode(asked))
      raise Locked.new(otherwise) unless answer.ok?
      Keys.new(answer.body["access_token"].as_s, answer.body["refresh_token"].as_s, realm)
    rescue KeyError | TypeCastError
      raise Silent.new("QuickBooks answered without a token")
    end

    private def self.app : App
      app? || raise Locked.new("QuickBooks is not set up here.")
    end

    protected def self.authorized : HTTP::Headers
      HTTP::Headers{"Authorization" => "Basic #{Base64.strict_encode("#{app.id}:#{app.secret}")}"}
    end

    protected def self.client(url : String) : Client
      Client.new("QuickBooks", URI.parse(Connections.stand_in("quickbooks") || url))
    end

    def initialize(@keys : Keys)
      @client = QuickBooks.client(Connections.sandbox? ? SANDBOX : URL)
    end

    def account : Provider::Account
      company = ask("GET", "/companyinfo/#{segment(@keys.realm)}")["CompanyInfo"]
      home = query("select * from Preferences", "Preferences").first?.try(&.dig?("CurrencyPrefs", "HomeCurrency", "value")).try(&.as_s?)
      home ||= "USD" if company["Country"]?.try(&.as_s?).in?("US", "USA")
      raise Locked.new("Northstar keeps its books in US dollars, and #{company["CompanyName"].as_s} in QuickBooks does not.") unless home == "USD"
      Provider::Account.new(@keys.realm, company["CompanyName"].as_s, nil)
    rescue KeyError | TypeCastError
      raise Silent.new("QuickBooks' answer about the company made no sense")
    end

    def accounts : Array(OutsideAccount)
      found = [] of JSON::Any
      MOST_PAGES.times do |page|
        some = query("select * from Account where Active = true startposition #{page * PAGE + 1} maxresults #{PAGE}", "Account")
        found.concat(some)
        return found.map { |one| outside(one) } if some.size < PAGE
      end
      raise Silent.new("QuickBooks did not come to an end")
    rescue KeyError | TypeCastError
      raise Silent.new("QuickBooks' list of accounts made no sense")
    end

    private def outside(one : JSON::Any) : OutsideAccount
      currency = one.dig?("CurrencyRef", "value").try(&.as_s?)
      barred = OWN_CONTROL[one["AccountType"].as_s]?
      barred ||= "It is kept in #{currency}" if currency && currency != "USD"
      OutsideAccount.new(
        id: one["Id"].as_s, name: one["FullyQualifiedName"]?.try(&.as_s?) || one["Name"].as_s, code: one["AcctNum"]?.try(&.as_s?).presence,
        category: one["Classification"].as_s, barred: barred,
      )
    end

    def creates? : Bool
      true
    end

    def create(account : Northstar::Account) : Nil
      ask("POST", "/account", {Name: AccountingProvider.name(account), AccountType: type(account)})
    end

    private def type(account : Northstar::Account) : String
      return account.purpose.try(&.lasting?) ? "Fixed Asset" : "Long Term Liability" if account.purpose
      case account.code
      when "1010" then "Bank"
      when "1520" then "Fixed Asset"
      when "2030" then "Credit Card"
      else
        case account.category
        when "Asset"     then "Other Current Asset"
        when "Liability" then "Other Current Liability"
        when "Equity"    then "Equity"
        when "Revenue"   then "Income"
        else                  "Expense"
        end
      end
    end

    # The number is on many entries when a company was connected before, so the note decides.
    def find(mark : ExportMark) : String?
      found = query("select * from JournalEntry where DocNumber = '#{mark.short}'", "JournalEntry")
      found.find { |one| one["PrivateNote"]?.try(&.as_s?).to_s.split(' ').includes?(mark.long) }.try(&.["Id"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("QuickBooks' list of journal entries made no sense")
    end

    def send(entry : JournalEntry, accounts : Hash(String, String), mark : ExportMark) : String
      lines = entry.lines.map do |line|
        {
          DetailType: "JournalEntryLineDetail", Amount: dollars(line.debit > 0 ? line.debit : line.credit), Description: entry.description[0, MAX_NOTE],
          JournalEntryLineDetail: {PostingType: line.debit > 0 ? "Debit" : "Credit", AccountRef: {value: accounts[line.account]}},
        }
      end
      body = {DocNumber: mark.short, TxnDate: Dates::WIRE.format(entry.posting_date), PrivateNote: "#{entry.description[0, MAX_NOTE]} #{mark.long}", Line: lines}
      ask("POST", "/journalentry", body, mark.request)["JournalEntry"]["Id"].as_s
    rescue KeyError | TypeCastError
      raise Silent.new("QuickBooks took a journal entry without saying its number")
    end

    def revoke : Bool
      headers = QuickBooks.authorized.merge!({"Content-Type" => "application/json"})
      QuickBooks.client(LEAVING).ask("POST", "/v2/oauth2/tokens/revoke", headers, {token: @keys.renewal}.to_json).ok?
    end

    private def query(statement : String, kind : String) : Array(JSON::Any)
      ask("GET", "/query", more: {"query" => statement})["QueryResponse"][kind]?.try(&.as_a) || [] of JSON::Any
    end

    private def ask(method : String, path : String, body = nil, request : String? = nil, more = {} of String => String) : JSON::Any
      headers = HTTP::Headers{"Authorization" => "Bearer #{@keys.access}", "Content-Type" => "application/json"}
      query = URI::Params.encode({"minorversion" => MINOR_VERSION, "requestid" => request}.compact.merge(more))
      answer = @client.ask(method, "/v3/company/#{segment(@keys.realm)}#{path}?#{query}", headers, body.try(&.to_json))
      return answer.body if answer.ok?
      raise Locked.new("QuickBooks does not let Northstar in any more. Connect it again.") if answer.status.in?(401, 403)
      reason = reason(answer.body)
      raise Silent.new("QuickBooks answered #{answer.status}") unless method == "POST" && answer.status == 400
      refuse(reason)
    end

    private def reason(body : JSON::Any) : String?
      first = (body["Fault"]? || body["fault"]?).try { |fault| fault["Error"]? || fault["error"]? }.try(&.as_a?).try(&.first?) || return
      [first["Message"]? || first["message"]?, first["Detail"]? || first["detail"]?].compact_map(&.try(&.as_s?).presence).uniq!.join(": ")
    end
  end
end
