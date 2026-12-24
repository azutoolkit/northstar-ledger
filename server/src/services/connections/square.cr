require "./client"

module Northstar
  # Square, through the app of whoever runs Northstar. A company allows it access with one click.
  class Connections::Square < Connections::Provider
    # What Square calls the behaviour this was written for.
    VERSION = "2026-12-16"
    URL     = "https://connect.squareup.com"
    SANDBOX = "https://connect.squareupsandbox.com"
    # A token lasts 30 days. Square asks for a new one every week, so that one bad week harms nobody.
    RENEWAL = 7.days
    ALLOWED = %w[MERCHANT_PROFILE_READ ORDERS_READ ORDERS_WRITE PAYMENTS_READ PAYMENTS_WRITE PAYOUTS_READ]

    # `renewal` gets new access tokens, and does not end by itself.
    record Keys, access : String, renewal : String do
      include JSON::Serializable
    end

    record App, id : String, secret : String

    def self.app? : App?
      id, secret = Azu::Env.fetch?("SQUARE_APP_ID"), Azu::Env.fetch?("SQUARE_APP_SECRET")
      App.new(id, secret) if id && secret
    end

    # Where the browser goes to allow access. `state` comes back with the answer.
    def self.address(state : String) : String
      app = app? || raise Locked.new("Square is not set up here.")
      query = URI::Params.build do |form|
        form.add "client_id", app.id
        form.add "scope", ALLOWED.join(' ')
        form.add "state", state
        # Asks who they are even when somebody is signed in at Square. The sandbox does not know it.
        form.add "session", "false" unless Connections.sandbox?
      end
      "#{url}/oauth2/authorize?#{query}"
    end

    # What a code that came back is good for. It works once, for five minutes.
    def self.keys_for(code : String) : Keys
      keys({grant_type: "authorization_code", code: code}, "Square did not accept the answer. Connect it again.")
    end

    def self.renewed(keys : Keys) : Keys
      keys({grant_type: "refresh_token", refresh_token: keys.renewal}, "Square does not let Northstar in any more. Connect it again.")
    end

    private def self.keys(asked, otherwise : String) : Keys
      app = app? || raise Locked.new("Square is not set up here.")
      answer = client.ask("POST", "/oauth2/token", headers, {client_id: app.id, client_secret: app.secret}.merge(asked).to_json)
      raise Locked.new(otherwise) unless answer.ok?
      Keys.new(answer.body["access_token"].as_s, answer.body["refresh_token"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("Square answered without a token")
    end

    protected def self.url : String
      Connections.stand_in("square") || (Connections.sandbox? ? SANDBOX : URL)
    end

    protected def self.client : Client
      Client.new("Square", URI.parse(url))
    end

    protected def self.headers(authorization : String? = nil) : HTTP::Headers
      headers = HTTP::Headers{"Square-Version" => VERSION, "Content-Type" => "application/json"}
      headers["Authorization"] = authorization if authorization
      headers
    end

    def initialize(@keys : Keys, @place_id : String?)
    end

    def account : Account
      merchant = ask("GET", "/v2/merchants/me")["merchant"]
      places = (ask("GET", "/v2/locations")["locations"]?.try(&.as_a) || [] of JSON::Any).select { |place| takes_dollars?(place) }
      raise Locked.new("This Square account has no location that takes card payments in US dollars.") if places.empty?
      Account.new(merchant["id"].as_s, merchant["business_name"]?.try(&.as_s?) || "Square account", places.map { |place| Place.new(id: place["id"].as_s, name: place["name"]?.try(&.as_s?) || "Unnamed location") })
    rescue KeyError | TypeCastError
      raise Silent.new("Square's answer about the account made no sense")
    end

    def revoke : Bool
      app = Square.app? || return false
      body = {client_id: app.id, access_token: @keys.access}.to_json
      Square.client.ask("POST", "/oauth2/revoke", Square.headers("Client #{app.secret}"), body).ok?
    end

    private def takes_dollars?(place : JSON::Any) : Bool
      abilities = place["capabilities"]?.try(&.as_a.map(&.as_s)) || [] of String
      place["status"]?.try(&.as_s) == "ACTIVE" && place["currency"]?.try(&.as_s) == "USD" && abilities.includes?("CREDIT_CARD_PROCESSING")
    end

    private def ask(method : String, path : String, body = nil) : JSON::Any
      answer = Square.client.ask(method, path, Square.headers("Bearer #{@keys.access}"), body.try(&.to_json))
      return answer.body if answer.ok?
      raise Locked.new("Square does not let Northstar in any more. Connect it again.") if answer.status.in?(401, 403)
      raise Silent.new("Square answered #{answer.status}: #{answer.problem}")
    end
  end
end
