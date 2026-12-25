require "./bank"
require "./client"

module Northstar
  # Most banks in the United States, through the Plaid account of whoever runs Northstar. Somebody signs in at their bank
  # on a page of Plaid's, so no password of a bank comes near these books. Plaid asks a bank a few times a day.
  class Connections::Plaid < Connections::Bank
    URL     = "https://production.plaid.com"
    SANDBOX = "https://sandbox.plaid.com"
    PAGE    = 500
    # Lines may change while they are read page by page. Then it starts over.
    MOST_STARTS =   4
    MOST_PAGES  = 200
    KINDS       = %w[checking savings]
    # How many days of the past Plaid is asked for. It cannot be asked for more later, when opening balances begin earlier.
    HISTORY = 730
    # The access is over, whatever we do.
    GONE = %w[INVALID_ACCESS_TOKEN ITEM_NOT_FOUND ITEM_NOT_SUPPORTED]

    # `access` opens one sign-in at one bank, and does not end by itself.
    record Keys, access : String, item : String do
      include JSON::Serializable
    end

    record App, id : String, secret : String

    # Somebody's way to Plaid's page and back. Who signs in again keeps the keys there are.
    record Visit, session : String, renews : Bool do
      include JSON::Serializable
    end

    def self.app? : App?
      id, secret = Azu::Env.fetch?("PLAID_CLIENT_ID"), Azu::Env.fetch?("PLAID_SECRET")
      App.new(id, secret) if id && secret
    end

    # The page to sign in on, and what to ask Plaid for afterwards. `back` is where it leads to in the end, also when
    # nothing came of it. `who` is a name for the company that says nothing about it.
    def self.visit(who : String, back : String, lasting : Time::Span, keys : Keys? = nil) : {String, Visit}
      asked = {
        client_name: "Northstar", language: "en", country_codes: ["US"], user: {client_user_id: who},
        hosted_link: {completion_redirect_uri: back, url_lifetime_seconds: lasting.total_seconds.to_i},
      }
      answer = keys ? ask("/link/token/create", asked.merge({access_token: keys.access})) : ask("/link/token/create", asked.merge({
        products: ["transactions"], transactions: {days_requested: HISTORY},
        account_filters: {depository: {account_subtypes: KINDS}},
      }))
      {answer["hosted_link_url"].as_s, Visit.new(answer["link_token"].as_s, renews: !keys.nil?)}
    rescue KeyError | TypeCastError
      raise Silent.new("Plaid answered without a page to sign in on")
    end

    # What came of a visit: new keys, or nil when nobody finished it.
    def self.keys_from(visit : Visit) : Keys?
      sessions = ask("/link/token/get", {link_token: visit.session})["link_sessions"]?.try(&.as_a?) || [] of JSON::Any
      added = sessions.flat_map { |session| session.dig?("results", "item_add_results").try(&.as_a?) || [] of JSON::Any }
      token = added.last?.try(&.["public_token"].as_s) || return
      answer = ask("/item/public_token/exchange", {public_token: token})
      Keys.new(answer["access_token"].as_s, answer["item_id"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("Plaid's answer about a sign-in made no sense")
    end

    def self.ask(path : String, body) : JSON::Any
      app = app? || raise Locked.new("Plaid is not set up here.")
      client = Client.new("Plaid", URI.parse(Connections.stand_in("plaid") || (Connections.sandbox? ? SANDBOX : URL)))
      headers = HTTP::Headers{"Content-Type" => "application/json", "PLAID-CLIENT-ID" => app.id, "PLAID-SECRET" => app.secret}
      answer = client.ask("POST", path, headers, body.to_json)
      return answer.body if answer.ok?
      code = answer.body["error_code"]?.try(&.as_s?) || "no reason"
      raise Ended.new("Your bank does not let Northstar in any more. Connect it again.") if code.in?(GONE)
      raise Locked.new("Your bank asks you to sign in again.") if answer.body["error_type"]?.try(&.as_s?) == "ITEM_ERROR" && code != "PRODUCT_NOT_READY"
      raise Changed.new("Plaid's lines changed while they were read") if code == "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION"
      raise Refused.new(code)
    end

    # It said no, so it did nothing. `code` is Plaid's own word for why.
    class Refused < Silent
      getter code : String

      def initialize(@code)
        super("Plaid refused: #{@code}")
      end
    end

    # Signing in again does not help. It takes a new connection.
    class Ended < Locked
    end

    private class Changed < Silent
    end

    def initialize(@keys : Keys, @place_id : String?)
    end

    # The account is one sign-in at one bank. Signing in anew makes another one.
    def account : Account
      answer = ask("/accounts/get")
      places = answer["accounts"].as_a.select { |one| usable?(one) }.map { |one| Place.new(id: one["account_id"].as_s, name: named(one)) }
      raise Locked.new("There is no checking or savings account in US dollars among those you chose.") if places.empty?
      Account.new(@keys.item, answer.dig?("item", "institution_name").try(&.as_s?).presence || "Your bank", places)
    rescue KeyError | TypeCastError
      raise Silent.new("Plaid's answer about the account made no sense")
    end

    def read(from : Day, cursor : String?) : Reading
      MOST_STARTS.times do
        return read_on(cursor)
      rescue Changed
        next
      end
      raise Silent.new("Plaid's lines kept changing while they were read")
    rescue KeyError | TypeCastError | Time::Format::Error
      raise Silent.new("Plaid's list of transactions made no sense")
    end

    # Whether the bank still lets Plaid in.
    def signed_in? : Bool
      ask("/item/get")["item"]["error"]?.try(&.raw).nil?
    rescue Locked
      false
    end

    # Plaid charges for a sign-in until it is removed.
    def revoke : Bool
      ask("/item/remove")
      true
    rescue Ended
      true
    end

    # What counts is what holds after the last page: a line may come on one and be gone on the next.
    private def read_on(cursor : String?) : Reading
      lines = {} of String => BankNews::Line
      gone, balance = Set(String).new, nil
      MOST_PAGES.times do
        answer = ask("/transactions/sync", {
          cursor: cursor || "", count: PAGE, options: {account_id: @place_id, include_original_description: true},
        })
        (answer["added"].as_a + answer["modified"].as_a).each { |one| take(one, lines, gone) }
        answer["removed"].as_a.each do |one|
          id = one["transaction_id"].as_s
          lines.delete(id)
          gone << id
        end
        balance = balance_in(answer) || balance
        cursor = answer["next_cursor"].as_s.presence || cursor
        next if answer["has_more"].as_bool
        complete = answer["transactions_update_status"]?.try(&.as_s?).in?("HISTORICAL_UPDATE_COMPLETE", nil)
        return Reading.new(BankNews.new(lines.values, gone.to_a), cursor, balance, complete)
      end
      raise Silent.new("Plaid did not come to an end")
    end

    # Plaid writes what went out above zero.
    private def take(one : JSON::Any, lines : Hash(String, BankNews::Line), gone : Set(String)) : Nil
      return if one["pending"].as_bool || one["account_id"].as_s != @place_id
      raise Silent.new("Plaid sent another currency than dollars") unless one["iso_currency_code"]?.try(&.as_s?).in?("USD", nil)
      text = one["original_description"]?.try(&.as_s?).presence || one["name"]?.try(&.as_s?)
      id = one["transaction_id"].as_s
      gone.delete(id)
      lines[id] = BankNews::Line.new(id, Dates::WIRE.parse(one["date"].as_s), -Bank.cents(one["amount"]), Bank.words(text, one["merchant_name"]?.try(&.as_s?)))
    end

    private def balance_in(answer : JSON::Any) : Cents?
      account = answer["accounts"]?.try(&.as_a?).try(&.find { |one| one["account_id"].as_s == @place_id })
      current = account.try(&.dig?("balances", "current")) || return
      Bank.cents(current) unless current.raw.nil?
    end

    private def usable?(account : JSON::Any) : Bool
      account["type"].as_s == "depository" && account["subtype"]?.try(&.as_s?).in?(KINDS) && account.dig?("balances", "iso_currency_code").try(&.as_s?).in?("USD", nil)
    end

    private def named(account : JSON::Any) : String
      mask = account["mask"]?.try(&.as_s?).presence
      mask ? "#{account["name"].as_s}, ending in #{mask}" : account["name"].as_s
    end

    private def ask(path : String, body = NamedTuple.new) : JSON::Any
      Plaid.ask(path, {access_token: @keys.access}.merge(body))
    end
  end
end
