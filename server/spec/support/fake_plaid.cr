require "./fake_service"

module Northstar::Specs
  # Stands in for Plaid, and for a bank behind it. What happens there is a list of changes; a cursor is a place in it.
  class FakePlaid < FakeService
    ID     = "plaid-spec-client"
    SECRET = "plaid-spec-secret"

    record Change, kind : String, line : Hash(String, JSON::Any)
    record Visit, access : String?, days : Int32?, back : String, who : String do
      property finished = false
    end

    getter changes = [] of Change
    getter visits = {} of String => FakePlaid::Visit
    # Accesses that cost money.
    getter items = {} of String => String
    property accounts = [] of JSON::Any
    property page = 500
    # What the bank says about everybody's sign-in.
    property problem : {String, String}? = nil
    # How many times the lines change while they are read.
    property mutations = 0
    property update = "HISTORICAL_UPDATE_COMPLETE"

    def begin : Nil
      [changes, visits, items].each(&.clear)
      @problem, @mutations, @update, @page = nil, 0, "HISTORICAL_UPDATE_COMPLETE", 500
      @accounts = [account("chk", 10.0)]
      begin_transfers
    end

    def account(id : String, balance : Float64? = 0.0, kind = "checking", type = "depository", currency = "USD") : JSON::Any
      JSON.parse({account_id: id, name: "Plaid #{id}", mask: "0000", type: type, subtype: kind, balances: {current: balance, iso_currency_code: currency}}.to_json)
    end

    # Money that went out is above zero here.
    def say(kind : String, id : String, amount : Float64 = 0.0, on : Day = Time.utc, text : String? = "ACH HARBOR", pending = false) : Nil
      @changes << Change.new(kind, JSON.parse({
        transaction_id: id, account_id: "chk", amount: amount, date: Dates::WIRE.format(on), pending: pending, name: "Harbor", merchant_name: nil,
        original_description: text, iso_currency_code: "USD",
      }.to_json).as_h)
    end

    # Somebody signs in at the bank, and comes back with what the address carries.
    def sign_in(finishing = true) : String
      token = visits.keys.last
      visit = visits[token]
      visit.finished = finishing
      visits[token] = visit
      @problem = nil if finishing && visit.access
      URI.parse(visit.back).query_params["state"]
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      return refuse("INVALID_INPUT", "INVALID_API_KEYS") unless {asked.headers["PLAID-CLIENT-ID"]?, asked.headers["PLAID-SECRET"]?} == {ID, SECRET}
      body = asked.json
      transfers(asked.path, body).try { |found| return found }
      if access = body["access_token"]?.try(&.as_s)
        return refuse("INVALID_INPUT", "INVALID_ACCESS_TOKEN") unless items.has_key?(access)
        return refuse(*problem.as({String, String})) if problem && !asked.path.in?("/link/token/create", "/item/remove", "/item/get", "/accounts/get")
      end
      respond(asked.path, body)
    end

    private def respond(path : String, body : JSON::Any) : {Int32, JSON::Any}
      case path
      when "/link/token/create"          then visit(body)
      when "/link/token/get"             then sessions(visits[body["link_token"].as_s])
      when "/item/public_token/exchange" then exchange
      when "/accounts/get"               then say(200, {accounts: accounts, item: {item_id: items[body["access_token"].as_s], institution_name: "First Platypus Bank"}})
      when "/item/get"                   then say(200, {item: {error: problem.try { |type, code| {error_type: type, error_code: code} }}})
      when "/transactions/sync"          then sync(body)
      when "/item/remove"                then items.delete(body["access_token"].as_s).try { say(200, {request_id: "r"}) } || refuse("INVALID_INPUT", "INVALID_ACCESS_TOKEN")
      else                                    refuse("INVALID_REQUEST", "NOT_FOUND")
      end
    end

    private def visit(body : JSON::Any) : {Int32, JSON::Any}
      token = "link-#{Random::Secure.hex(6)}"
      visits[token] = Visit.new(body["access_token"]?.try(&.as_s), body.dig?("transactions", "days_requested").try(&.as_i), body["hosted_link"]["completion_redirect_uri"].as_s, body["user"]["client_user_id"].as_s)
      say(200, {link_token: token, hosted_link_url: "https://secure.plaid.com/hl/#{token}"})
    end

    private def sessions(visit : Visit) : {Int32, JSON::Any}
      added = visit.finished && visit.access.nil? ? [{public_token: "public-1"}] : [] of {public_token: String}
      say(200, {link_sessions: [{finished_at: "2026-12-24T10:00:00Z", results: {item_add_results: added}}]})
    end

    private def exchange : {Int32, JSON::Any}
      access, item = "access-#{Random::Secure.hex(6)}", "item-#{Random::Secure.hex(4)}"
      items[access] = item
      say(200, {access_token: access, item_id: item})
    end

    private def sync(body : JSON::Any) : {Int32, JSON::Any}
      from = body["cursor"].as_s.presence.try(&.lchop("c").to_i) || 0
      if from > 0 && @mutations > 0
        @mutations -= 1
        return refuse("TRANSACTIONS_ERROR", "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION")
      end
      part = changes.skip(from).first(page)
      till = from + part.size
      said = %w[added modified removed].to_h { |kind| {kind, part.select(&.kind.==(kind)).map(&.line)} }
      say(200, said.merge({"next_cursor" => till == 0 ? "" : "c#{till}", "has_more" => till < changes.size, "transactions_update_status" => update, "accounts" => accounts}))
    end

    private def refuse(type : String, code : String) : {Int32, JSON::Any}
      say(400, {error_type: type, error_code: code, error_message: "no"})
    end
  end
end
