require "./client"
require "./accounting_provider"

module Northstar
  # Xero, through the app of whoever runs Northstar. Somebody signs in there, and may allow several companies at once.
  class Connections::Xero < Connections::AccountingProvider
    ALLOW  = "https://login.xero.com"
    TOKENS = "https://identity.xero.com"
    URL    = "https://api.xero.com"
    SCOPES = "offline_access accounting.manualjournals accounting.settings"
    # A token lasts half an hour.
    RENEWAL = 25.minutes
    # Somebody may see many, and each has to be asked for its currency.
    MOST_COMPANIES = 25
    CATEGORIES     = {"ASSET" => "Asset", "LIABILITY" => "Liability", "EQUITY" => "Equity", "REVENUE" => "Revenue", "EXPENSE" => "Expense"}
    # What only Xero itself writes to.
    OWN = {"DEBTORS" => "Only Xero's own invoices go there", "CREDITORS" => "Only Xero's own bills go there", "RETAINEDEARNINGS" => "Xero works it out itself"}

    record Keys, access : String, renewal : String do
      include JSON::Serializable
    end

    record App, id : String, secret : String

    def self.app? : App?
      id, secret = Azu::Env.fetch?("XERO_APP_ID"), Azu::Env.fetch?("XERO_APP_SECRET")
      App.new(id, secret) if id && secret
    end

    # Where the browser comes back to. Xero has to know the same address.
    def self.back : String
      "#{Letters.address}/connect"
    end

    def self.address(state : String) : String
      query = URI::Params.encode({response_type: "code", client_id: app.id, redirect_uri: back, scope: SCOPES, state: state})
      "#{Connections.stand_in("xero") || ALLOW}/identity/connect/authorize?#{query}"
    end

    def self.keys_for(code : String) : Keys
      keys({grant_type: "authorization_code", code: code, redirect_uri: back}, "Xero did not accept the answer. Connect it again.")
    end

    def self.renewed(keys : Keys) : Keys
      keys({grant_type: "refresh_token", refresh_token: keys.renewal}, "Xero does not let Northstar in any more. Connect it again.")
    end

    private def self.keys(asked, otherwise : String) : Keys
      answer = post("/connect/token", asked)
      raise Locked.new(otherwise) unless answer.ok?
      Keys.new(answer.body["access_token"].as_s, answer.body["refresh_token"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("Xero answered without a token")
    end

    protected def self.post(path : String, asked) : Client::Answer
      headers = HTTP::Headers{"Authorization" => "Basic #{Base64.strict_encode("#{app.id}:#{app.secret}")}", "Content-Type" => "application/x-www-form-urlencoded"}
      client(TOKENS).ask("POST", path, headers, URI::Params.encode(asked))
    end

    private def self.app : App
      app? || raise Locked.new("Xero is not set up here.")
    end

    protected def self.client(url : String) : Client
      Client.new("Xero", URI.parse(Connections.stand_in("xero") || url))
    end

    @accounts : Array(JSON::Any)?

    def initialize(@keys : Keys, @place_id : String?)
      @client = Xero.client(URL)
    end

    # The account is the person who signed in. Each company they allowed is a place.
    def account : Provider::Account
      places = connections.first(MOST_COMPANIES).select { |one| dollars?(one["tenantId"].as_s) }
        .map { |one| Place.new(id: one["tenantId"].as_s, name: one["tenantName"].as_s) }
      raise Locked.new("Northstar keeps its books in US dollars, and no company you allowed in Xero does.") if places.empty?
      Provider::Account.new(person, places.size == 1 ? places.first.name : "Xero", places)
    rescue KeyError | TypeCastError
      raise Silent.new("Xero's list of companies made no sense")
    end

    # The token came from Xero itself, so what is in it needs no other proof.
    private def person : String
      JSON.parse(Base64.decode_string(@keys.access.split('.')[1]))["xero_userid"].as_s
    rescue IndexError | Base64::Error | JSON::ParseException
      raise Silent.new("Xero did not say who signed in")
    end

    private def connections : Array(JSON::Any)
      list("GET", "/connections", nil).as_a.select { |one| one["tenantType"].as_s == "ORGANISATION" }
    end

    private def dollars?(tenant : String) : Bool
      list("GET", "/api.xro/2.0/Organisation", tenant)["Organisations"].as_a.first["BaseCurrency"].as_s == "USD"
    end

    def accounts : Array(OutsideAccount)
      read_accounts.map { |one| outside(one) }
    rescue KeyError | TypeCastError
      raise Silent.new("Xero's list of accounts made no sense")
    end

    private def read_accounts : Array(JSON::Any)
      @accounts = list("GET", "/api.xro/2.0/Accounts", @place_id)["Accounts"].as_a.select { |one| one["Status"]?.try(&.as_s?) != "ARCHIVED" }
    end

    private def outside(one : JSON::Any) : OutsideAccount
      code = one["Code"]?.try(&.as_s?).presence
      barred = OWN[one["SystemAccount"]?.try(&.as_s?)]?
      barred ||= "Xero takes no journals for a bank account" if one["Type"].as_s == "BANK"
      barred ||= "It has no code in Xero" unless code
      OutsideAccount.new(id: one["AccountID"].as_s, name: one["Name"].as_s, code: code, category: CATEGORIES[one["Class"].as_s], barred: barred)
    end

    def creates? : Bool
      true
    end

    def create(account : Northstar::Account) : Nil
      change("/api.xro/2.0/Accounts", {Code: "NS#{account.code}", Name: AccountingProvider.name(account), Type: type(account), TaxType: "NONE"})
    end

    private def type(account : Northstar::Account) : String
      return account.purpose.try(&.lasting?) ? "FIXED" : "TERMLIAB" if account.purpose
      case account.code
      when "1520" then "FIXED"
      else
        case account.category
        when "Asset"     then "CURRENT"
        when "Liability" then "CURRLIAB"
        when "Equity"    then "EQUITY"
        when "Revenue"   then "REVENUE"
        else                  "EXPENSE"
        end
      end
    end

    # Xero finds a journal by what is written on it, and only by all of it. So nothing else is.
    private def narration(mark : ExportMark) : String
      "Northstar #{mark.short} (#{mark.export_id})"
    end

    def find(mark : ExportMark) : String?
      query = URI::Params.encode({"where" => %(Narration=="#{narration(mark)}")})
      list("GET", "/api.xro/2.0/ManualJournals?#{query}", @place_id)["ManualJournals"].as_a.first?.try(&.["ManualJournalID"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("Xero's list of journals made no sense")
    end

    def send(entry : JournalEntry, accounts : Hash(String, String), mark : ExportMark) : String
      lines = entry.lines.map do |line|
        {LineAmount: dollars(line.debit - line.credit), AccountCode: code(accounts[line.account]), Description: entry.description, TaxType: "NONE"}
      end
      journal = {Narration: narration(mark), Date: Dates::WIRE.format(entry.posting_date), Status: "POSTED", LineAmountTypes: "NoTax", JournalLines: lines}
      change("/api.xro/2.0/ManualJournals", journal, mark.request)["ManualJournals"].as_a.first["ManualJournalID"].as_s
    rescue KeyError | TypeCastError | IndexError | Enumerable::EmptyError
      raise Silent.new("Xero took a journal without saying its number")
    end

    # Journals name an account by its code, which somebody can give to another one. So the codes are read afresh each time
    # entries go out.
    private def code(id : String) : String
      found = (@accounts || read_accounts).find { |one| one["AccountID"].as_s == id } || refuse("An account you chose is not in Xero any more, or was archived. Make it active again there, or choose another one.")
      found["Code"]?.try(&.as_s?).presence || refuse("#{found["Name"].as_s} has no code in Xero any more.")
    end

    # Ends it for every company this person allowed. It is asked for only when no other books here use them.
    def revoke : Bool
      Xero.post("/connect/revocation", {token: @keys.renewal}).ok?
    end

    private def list(method : String, path : String, tenant : String?) : JSON::Any
      answer = @client.ask(method, path, headers(tenant))
      return answer.body if answer.ok?
      check_keys(answer)
      raise Silent.new("Xero answered #{answer.status}")
    end

    private def change(path : String, body, request : String? = nil) : JSON::Any
      headers = headers(@place_id)
      headers["Idempotency-Key"] = request if request
      answer = @client.ask("PUT", path, headers, body.to_json)
      return answer.body if answer.ok?
      check_keys(answer)
      raise Silent.new("Xero answered #{answer.status}") unless answer.status == 400
      refuse(reason(answer.body))
    end

    private def check_keys(answer : Client::Answer) : Nil
      raise Locked.new("Xero does not let Northstar in any more. Connect it again.") if answer.status.in?(401, 403)
    end

    private def reason(body : JSON::Any) : String?
      errors = body["Elements"]?.try(&.as_a?).try(&.flat_map { |one| one["ValidationErrors"]?.try(&.as_a?) || [] of JSON::Any })
      said = errors.try(&.compact_map(&.["Message"]?.try(&.as_s?))).try(&.uniq.join(" "))
      said.presence || body["Message"]?.try(&.as_s?)
    end

    private def headers(tenant : String?) : HTTP::Headers
      headers = HTTP::Headers{"Authorization" => "Bearer #{@keys.access}", "Content-Type" => "application/json"}
      headers["xero-tenant-id"] = tenant if tenant
      headers
    end
  end
end
