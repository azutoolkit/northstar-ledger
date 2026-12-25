require "./client"
require "./accounting_provider"

module Northstar
  # NetSuite, through an integration somebody makes there for Northstar alone. Northstar shows who it is with a key it made itself.
  class Connections::NetSuite < Connections::AccountingProvider
    HOST       = /\A([a-z0-9]+(?:-[a-z0-9]+)*)\.suitetalk\.api\.netsuite\.com\z/
    TOKEN_PATH = "/services/rest/auth/oauth2/v1/token"
    PAGE       = 1_000
    MOST_PAGES =    20
    MAX_MEMO   =   900
    # What NetSuite calls the kinds of accounts.
    CATEGORIES = {
      "Bank" => "Asset", "AcctRec" => "Asset", "UnbilledRec" => "Asset", "OthCurrAsset" => "Asset", "FixedAsset" => "Asset", "OthAsset" => "Asset", "DeferExpense" => "Asset",
      "AcctPay" => "Liability", "CredCard" => "Liability", "OthCurrLiab" => "Liability", "LongTermLiab" => "Liability", "DeferRevenue" => "Liability", "Equity" => "Equity",
      "Income" => "Revenue", "OthIncome" => "Revenue", "COGS" => "Expense", "Expense" => "Expense", "OthExpense" => "Expense",
    }
    BARRED = {"AcctRec" => "Its lines need a customer in NetSuite", "AcctPay" => "Its lines need a vendor in NetSuite"}

    # `company` is the first part of the address NetSuite gives a company, and `pem` our half of the key.
    record Keys, company : String, client_id : String, certificate_id : String, pem : String do
      include JSON::Serializable
    end

    # The company an address is for. Nobody may have us send a token anywhere else.
    def self.company(address : String) : String
      HOST.match(address.strip.downcase.lchop("https://").rstrip('/')).try(&.[1]) ||
        raise Locked.new("This is not the address NetSuite shows as SuiteTalk. It ends in .suitetalk.api.netsuite.com.")
    end

    @token : String?

    def initialize(@keys : Keys, @place_id : String?)
      @url = "https://#{@keys.company}.suitetalk.api.netsuite.com"
      @client = Client.new("NetSuite", URI.parse(Connections.stand_in("netsuite") || @url))
    end

    # Its subsidiaries are the places. A company without any has none.
    def account : Provider::Account
      places = subsidiaries
      if places
        ours = places.select { |one| one["symbol"]?.try(&.as_s?) == "USD" }.map { |one| Place.new(id: one["id"].as_s, name: one["name"].as_s) }
        raise Locked.new("Northstar keeps its books in US dollars, and no subsidiary in NetSuite does.") if ours.empty?
      else
        home = rows("SELECT symbol FROM currency WHERE isbasecurrency = 'T'").first?.try(&.["symbol"].as_s)
        raise Locked.new("Northstar keeps its books in US dollars, and this NetSuite account does not.") unless home == "USD"
      end
      Provider::Account.new(@keys.company, "NetSuite #{@keys.company.upcase}", ours)
    rescue ex : Refused
      raise Locked.new("NetSuite does not show what Northstar needs: #{ex.message} Check the permissions of the role.")
    rescue KeyError | TypeCastError
      raise Silent.new("NetSuite's answer about the company made no sense")
    end

    # Nil where there is no such thing: only NetSuite OneWorld has subsidiaries.
    private def subsidiaries : Array(JSON::Any)?
      rows(<<-SQL)
        SELECT subsidiary.id, subsidiary.name, currency.symbol FROM subsidiary LEFT JOIN currency ON currency.id = subsidiary.currency
        WHERE subsidiary.isinactive = 'F' AND subsidiary.iselimination = 'F' ORDER BY subsidiary.id
        SQL

    rescue Refused
      nil
    end

    def accounts : Array(OutsideAccount)
      rows("SELECT id, acctnumber, fullname, accttype, issummary FROM account WHERE isinactive = 'F' ORDER BY acctnumber, id").compact_map do |one|
        kind = one["accttype"].as_s
        # Those without an amount in dollars are in no journal.
        category = CATEGORIES[kind]? || next
        barred = BARRED[kind]?
        barred ||= "It only adds up others" if one["issummary"]?.try(&.as_s?) == "T"
        OutsideAccount.new(id: one["id"].as_s, name: one["fullname"].as_s, code: one["acctnumber"]?.try(&.as_s?).presence, category: category, barred: barred)
      end
    rescue ex : Refused
      raise Locked.new("NetSuite does not show its accounts: #{ex.message} Check the permissions of the role.")
    rescue KeyError | TypeCastError
      raise Silent.new("NetSuite's list of accounts made no sense")
    end

    # The role somebody made for us may not, and should not.
    def creates? : Bool
      false
    end

    def create(account : Northstar::Account) : Nil
      refuse("Northstar makes no accounts in NetSuite.")
    end

    def find(mark : ExportMark) : String?
      answer = ask("GET", "/services/rest/record/v1/journalEntry/eid:#{mark.long}")
      return if answer.status == 404
      raise Silent.new("NetSuite answered #{answer.status}") unless answer.ok?
      answer.body["id"].as_s
    rescue KeyError | TypeCastError
      raise Silent.new("NetSuite's answer about a journal entry made no sense")
    end

    # Its external id is there once, so NetSuite itself refuses a second one.
    def send(entry : JournalEntry, accounts : Hash(String, String), mark : ExportMark) : String
      memo = entry.description[0, MAX_MEMO]
      lines = entry.lines.map do |line|
        side = line.debit > 0 ? {"debit" => dollars(line.debit)} : {"credit" => dollars(line.credit)}
        {"account" => {"id" => accounts[line.account]}, "memo" => memo}.merge(side)
      end
      body = {"externalId" => mark.long, "tranDate" => Dates::WIRE.format(entry.posting_date), "memo" => "#{mark.short} #{memo}", "line" => {"items" => lines}}
      body = body.merge({"subsidiary" => {"id" => @place_id}}) if @place_id
      answer = ask("POST", "/services/rest/record/v1/journalEntry", body)
      if answer.ok?
        return answer.location.try(&.split('/').last.presence) || raise Silent.new("NetSuite took a journal entry without saying its number")
      end
      raise Silent.new("NetSuite answered #{answer.status}") unless answer.status == 400
      refuse(reason(answer.body))
    end

    # Only somebody at the company can revoke a certificate.
    def revoke : Bool
      false
    end

    # What a query answers, a page at a time. All of it is text.
    private def rows(query : String) : Array(JSON::Any)
      found = [] of JSON::Any
      MOST_PAGES.times do |page|
        answer = ask("POST", "/services/rest/query/v1/suiteql?limit=#{PAGE}&offset=#{page * PAGE}", {q: query}, {"Prefer" => "transient"})
        refuse(reason(answer.body)) if answer.status == 400
        raise Silent.new("NetSuite answered #{answer.status}") unless answer.ok?
        found.concat(answer.body["items"].as_a)
        return found unless answer.body["hasMore"]?.try(&.as_bool?)
      end
      raise Silent.new("NetSuite did not come to an end")
    end

    private def ask(method : String, path : String, body = nil, more = {} of String => String) : Client::Answer
      headers = HTTP::Headers{"Authorization" => "Bearer #{token}", "Content-Type" => "application/json"}
      more.each { |name, value| headers[name] = value }
      answer = @client.ask(method, path, headers, body.try(&.to_json))
      return answer unless answer.status.in?(401, 403)
      raise Locked.new("NetSuite does not let Northstar do this: #{reason(answer.body) || "it gave no reason"} Check the role and the integration there, and connect it again.")
    end

    # Lasts an hour, longer than anything here takes.
    private def token : String
      @token ||= begin
        query = URI::Params.encode({
          grant_type: "client_credentials", client_assertion_type: "urn:ietf:params:oauth:client-assertion-type:jwt-bearer", client_assertion: assertion,
        })
        answer = @client.ask("POST", TOKEN_PATH, HTTP::Headers{"Content-Type" => "application/x-www-form-urlencoded"}, query)
        raise Locked.new("NetSuite does not accept the certificate, the client ID or the certificate ID. Check all three, and that the integration is enabled.") unless answer.ok?
        answer.body["access_token"].as_s
      rescue KeyError | TypeCastError
        raise Silent.new("NetSuite answered without a token")
      end
    end

    # Says who we are, signed with our half of the key.
    private def assertion : String
      now = Azu::Clock.now.to_unix
      head = {typ: "JWT", alg: "ES256", kid: @keys.certificate_id}
      claims = {iss: @keys.client_id, scope: "rest_webservices", aud: "#{@url}#{TOKEN_PATH}", iat: now, exp: now + 300}
      said = {head, claims}.map { |part| Base64.urlsafe_encode(part.to_json, padding: false) }.join('.')
      "#{said}.#{Base64.urlsafe_encode(SigningKey.read(@keys.pem).sign(said), padding: false)}"
    end

    private def reason(body : JSON::Any) : String?
      first = body["o:errorDetails"]?.try(&.as_a?).try(&.first?)
      (first.try(&.["detail"]?) || body["title"]?).try(&.as_s?)
    end
  end
end
