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
      order = ask("POST", "/v2/checkout/orders", {
        intent:         "CAPTURE",
        purchase_units: [{description: title, custom_id: checkout.id, amount: {currency_code: "USD", value: dollars(checkout.amount)}}],
        payment_source: {paypal: {experience_context: {
          shipping_preference: "NO_SHIPPING", user_action: "PAY_NOW", return_url: back, cancel_url: back.split('?').first,
        }}},
      }, once: checkout.id)
      link = order["links"].as_a.find { |one| one["rel"].as_s.in?("payer-action", "approve") }
      Started.new(order["id"].as_s, (link || raise KeyError.new("There is no link to pay"))["href"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("PayPal answered without a page to pay on")
    end

    # A customer only agrees at PayPal. The money moves when it is collected.
    def collect(checkout : Checkout, owed : Proc(Bool)) : Look
      order = order(checkout) || return Look.new(Standing::ENDED, [] of OnlinePayment)
      return seen(order) unless order["status"].as_s == "APPROVED" && owed.call
      answer = send("POST", "/v2/checkout/orders/#{segment(checkout.outside)}/capture", {} of String => String, once: "collect-#{checkout.id}")
      return seen(answer.body) if answer.ok?
      # Somebody else collected it, or the customer has to choose another way to pay. The order knows.
      return look(checkout) if answer.status == 422
      read(answer)
      look(checkout)
    rescue KeyError | TypeCastError
      raise Silent.new("PayPal's answer about an order made no sense")
    end

    def look(checkout : Checkout) : Look
      order = order(checkout)
      order ? seen(order) : Look.new(Standing::ENDED, [] of OnlinePayment)
    rescue KeyError | TypeCastError
      raise Silent.new("PayPal's answer about an order made no sense")
    end

    # What is never collected is never paid.
    def close(checkout : Checkout) : Look
      look = look(checkout)
      look.standing.open? ? look.copy_with(standing: Standing::ENDED) : look
    end

    # PayPal forgets an order after three hours.
    def lasting : Time::Span
      3.hours
    end

    # PayPal lists at most 31 days at once.
    LONGEST   = 30.days
    MOST_FEES = 50

    def news(since : Time, known : Set(String), without_fee : Array(String)) : ServiceNews
      now = Azu::Clock.now.to_utc
      details, from = [] of JSON::Any, since.to_utc
      while from < now
        till = {from + LONGEST, now}.min
        details.concat(transactions(from, till))
        from = till
      end
      news = PayPalHistory.new(details, known, now).news
      fees = without_fee.first(MOST_FEES).compact_map do |id|
        find("/v2/payments/captures/#{segment(id)}").try { |capture| online(capture).fee }.try { |fee| {id, fee} }
      end
      news.copy_with(fees: fees.to_h)
    rescue KeyError | TypeCastError | Time::Format::Error
      raise Silent.new("PayPal's list of transactions made no sense")
    end

    # Whole cents from "12.34". Anything else is not guessed at.
    def self.cents(money : JSON::Any) : Cents
      raise Silent.new("PayPal sent another currency than dollars") unless money["currency_code"].as_s == "USD"
      found = /\A(-?)(\d{1,13})(?:\.(\d{2}))?\z/.match(money["value"].as_s) || raise Silent.new("PayPal sent an amount that is none")
      size = found[2].to_i64 * 100 + (found[3]?.try(&.to_i64) || 0_i64)
      found[1] == "-" ? -size : size
    end

    # More than any company has in a month.
    MOST_PAGES = 100

    private def transactions(from : Time, till : Time) : Array(JSON::Any)
      found = [] of JSON::Any
      (1..MOST_PAGES).each do |page|
        query = URI::Params.encode({"start_date" => from.to_rfc3339, "end_date" => till.to_rfc3339, "page_size" => "500", "page" => page.to_s})
        answer = ask("GET", "/v1/reporting/transactions?#{query}")
        found.concat(answer["transaction_details"]?.try(&.as_a?) || [] of JSON::Any)
        return found if page >= (answer["total_pages"]?.try(&.as_i?) || 0)
      end
      raise Silent.new("PayPal did not come to an end")
    end

    private def order(checkout : Checkout) : JSON::Any?
      find("/v2/checkout/orders/#{segment(checkout.outside)}")
    end

    # Nil when PayPal has forgotten it, and for what belongs to another app or account that was connected before.
    private def find(path : String) : JSON::Any?
      answer = send("GET", path)
      # Being let in nowhere raises `Locked` here.
      account if answer.status == 403
      read(answer) unless answer.status.in?(403, 404)
    end

    private def seen(order : JSON::Any) : Look
      units = order["purchase_units"]?.try(&.as_a?) || [] of JSON::Any
      captures = units.flat_map { |unit| unit.dig?("payments", "captures").try(&.as_a?) || [] of JSON::Any }
      paid = captures.select(&.["status"].as_s.in?(TAKEN)).map { |capture| online(capture) }
      return Look.new(Standing::PAID, paid) if paid.present?
      return Look.new(Standing::PENDING, paid) if captures.any?(&.["status"].as_s.==("PENDING"))
      Look.new(order["status"].as_s.in?("VOIDED", "COMPLETED") ? Standing::ENDED : Standing::OPEN, paid)
    end

    # The money came, whatever happened to it later.
    TAKEN = %w[COMPLETED PARTIALLY_REFUNDED REFUNDED]

    private def online(capture : JSON::Any) : OnlinePayment
      OnlinePayment.new(
        service: "paypal", outside_id: capture["id"].as_s, amount: PayPal.cents(capture["amount"]),
        on: Dates.of(Time::Format::ISO_8601_DATE_TIME.parse(capture["create_time"].as_s)),
        fee: capture.dig?("seller_receivable_breakdown", "paypal_fee").try { |fee| PayPal.cents(fee) },
      )
    rescue Time::Format::Error
      raise Silent.new("PayPal sent a payment without a date")
    end

    private def dollars(amount : Cents) : String
      "#{amount // 100}.#{(amount % 100).to_s.rjust(2, '0')}"
    end

    private def segment(id : String) : String
      URI.encode_path_segment(id)
    end

    # Only the company can delete its app.
    def revoke : Bool
      false
    end

    private def ask(method : String, path : String, body = nil, once : String? = nil) : JSON::Any
      read send(method, path, body, once)
    end

    # The same name in `once` gets the same answer, and nothing happens twice.
    private def send(method : String, path : String, body = nil, once : String? = nil) : Client::Answer
      headers = HTTP::Headers{"Authorization" => "Bearer #{token}", "Content-Type" => "application/json", "Prefer" => "return=representation"}
      headers["PayPal-Request-Id"] = once if once
      @client.ask(method, path, headers, body.try(&.to_json))
    end

    private def read(answer : Client::Answer) : JSON::Any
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
