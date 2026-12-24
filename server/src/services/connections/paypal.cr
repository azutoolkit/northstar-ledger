require "base64"
require "./client"

module Northstar
  # PayPal, through an app the company makes for itself.
  class Connections::PayPal < Connections::Provider
    URL     = "https://api-m.paypal.com"
    SANDBOX = "https://api-m.sandbox.paypal.com"
    # Without it, nobody would hear of fees, refunds and withdrawals.
    SEARCH = "https://uri.paypal.com/services/reporting/search/read"

    record Keys, client_id : String, secret : String do
      include JSON::Serializable
    end

    @token : String?

    def initialize(@keys : Keys)
      @client = Client.new("PayPal", URI.parse(Connections.stand_in("paypal") || (Connections.sandbox? ? SANDBOX : URL)))
    end

    # PayPal gives the number of an account and not its name.
    def account : Account
      now = Azu::Clock.now.to_utc
      query = URI::Params.encode({"start_date" => (now - 1.day).to_rfc3339, "end_date" => now.to_rfc3339, "page_size" => "1"})
      number = ask("GET", "/v1/reporting/transactions?#{query}")["account_number"].as_s
      Account.new(number, "Account #{number}", nil)
    rescue KeyError | TypeCastError
      raise Silent.new("PayPal's answer about the account made no sense")
    end

    def start(checkout : Checkout, title : String, back : String) : Started
      raise Silent.new("Paying with PayPal is not built yet")
    end

    def look(checkout : Checkout) : Look
      raise Silent.new("Paying with PayPal is not built yet")
    end

    def close(checkout : Checkout) : Nil
    end

    def lasting : Time::Span
      1.hour
    end

    def news(since : Time, known : Set(String), without_fee : Array(String)) : ServiceNews
      ServiceNews.new([] of ServiceNews::Move, [] of ServiceNews::Sent, {} of String => Cents)
    end

    # Only the company can delete its app.
    def revoke : Bool
      false
    end

    private def ask(method : String, path : String, body = nil) : JSON::Any
      headers = HTTP::Headers{"Authorization" => "Bearer #{token}", "Content-Type" => "application/json"}
      answer = @client.ask(method, path, headers, body.try(&.to_json))
      return answer.body if answer.ok?
      raise Locked.new("PayPal does not let Northstar in any more. Connect it again.") if answer.status == 401
      raise Locked.new("PayPal does not allow this app everything Northstar needs. Check its features, then connect it again.") if answer.status == 403
      raise Silent.new("PayPal answered #{answer.status}: #{answer.problem}")
    end

    # Good for some hours, which is longer than anything here lives.
    private def token : String
      @token ||= begin
        basic = Base64.strict_encode("#{@keys.client_id}:#{@keys.secret}")
        headers = HTTP::Headers{"Authorization" => "Basic #{basic}", "Content-Type" => "application/x-www-form-urlencoded"}
        answer = @client.ask("POST", "/v1/oauth2/token", headers, "grant_type=client_credentials")
        raise Locked.new("PayPal does not know this client ID and secret.") if answer.status.in?(400, 401)
        raise Silent.new("PayPal answered #{answer.status}: #{answer.problem}") unless answer.ok?
        unless answer.body["scope"]?.try(&.as_s?).to_s.split(' ').includes?(SEARCH)
          raise Locked.new("This app may not search transactions yet. Tick “Transaction search” in its features. PayPal can take some hours until it counts.")
        end
        answer.body["access_token"].as_s
      rescue KeyError | TypeCastError
        raise Silent.new("PayPal answered without a token")
      end
    end
  end
end
