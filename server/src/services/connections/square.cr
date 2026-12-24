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

    def start(checkout : Checkout, title : String, back : String) : Started
      link = ask("POST", "/v2/online-checkout/payment-links", {
        idempotency_key:  checkout.id,
        quick_pay:        {name: title, price_money: {amount: checkout.amount, currency: "USD"}, location_id: @place_id},
        payment_note:     title,
        checkout_options: {
          redirect_url: back, allow_tipping: false, ask_for_shipping_address: false, enable_coupon: false, enable_loyalty: false,
          # A bank transfer takes days, and can still fail after that.
          accepted_payment_methods: {bank_account: false},
        },
      })["payment_link"]
      Started.new(link["order_id"].as_s, link["url"].as_s, link["id"].as_s)
    rescue KeyError | TypeCastError
      raise Silent.new("Square answered without a page to pay on")
    end

    # An order stays open after it was paid, so what counts are its payments.
    def look(checkout : Checkout) : Look
      order = order(checkout) || return Look.new(Standing::ENDED, [] of OnlinePayment)
      payments = (order["tenders"]?.try(&.as_a?) || [] of JSON::Any).compact_map { |tender| payment(tender["payment_id"]?.try(&.as_s?) || tender["id"].as_s) }
      paid = payments.select { |one| one["status"].as_s == "COMPLETED" }.map { |one| online(one) }
      return Look.new(Standing::PAID, paid) if paid.present?
      return Look.new(Standing::PENDING, paid) if payments.any?(&.["status"].as_s.in?("APPROVED", "PENDING"))
      Look.new(order["state"].as_s == "CANCELED" ? Standing::ENDED : Standing::OPEN, paid)
    rescue KeyError | TypeCastError
      raise Silent.new("Square's answer about an order made no sense")
    end

    # Square cancels the order of a page that is deleted. Only an order that says so is over, because a page may stay open
    # after a payment on it failed.
    def close(checkout : Checkout) : Look
      look = look(checkout)
      return look unless look.standing.open?
      checkout.link_id.try { |link| Square.client.ask("DELETE", "/v2/online-checkout/payment-links/#{segment(link)}", authorized) }
      look = look(checkout)
      return look unless look.standing.open?
      cancel(checkout)
      look = look(checkout)
      look.standing.open? ? raise StillOpen.new("Square did not close a page") : look
    end

    private def cancel(checkout : Checkout) : Nil
      order = order(checkout) || return
      body = {order: {location_id: order["location_id"], version: order["version"], state: "CANCELED"}}
      Square.client.ask("PUT", "/v2/orders/#{segment(checkout.outside)}", authorized, body.to_json)
    rescue KeyError
      raise Silent.new("Square's answer about an order made no sense")
    end

    private def order(checkout : Checkout) : JSON::Any?
      find("/v2/orders/#{segment(checkout.outside)}").try(&.["order"])
    end

    def lasting : Time::Span
      7.days
    end

    # Entries of a payout that are nothing but a price for something.
    FEES = %w[FEE PROCESSING_FEE PROCESSING_FEE_REFUND UNDO_PROCESSING_FEE_REFUND DEPOSIT_FEE DEPOSIT_FEE_REVERSED TAX_ON_FEE]
    # A payment has its fee some seconds after it, so there are never many without one.
    MOST_FEES = 50

    def news(since : Time, known : Set(String), without_fee : Array(String)) : ServiceNews
      from = since.to_utc.to_rfc3339
      refunds = pages("/v2/refunds", "refunds", {"location_id" => @place_id.to_s, "updated_at_begin_time" => from, "status" => "COMPLETED"})
      payouts = pages("/v2/payouts", "payouts", {"location_id" => @place_id.to_s, "begin_time" => from, "sort_order" => "ASC"})
      fees = without_fee.first(MOST_FEES).compact_map { |id| payment(id).try { |found| online(found).fee }.try { |fee| {id, fee} } }
      ServiceNews.new(refunds.map { |refund| refunded(refund) }, payouts.map { |payout| sent(payout, known) }, fees.to_h)
    rescue KeyError | TypeCastError | Time::Format::Error
      raise Silent.new("Square's answer about payouts made no sense")
    end

    private def refunded(refund : JSON::Any) : ServiceNews::Move
      at = refund["updated_at"]? || refund["created_at"]
      ServiceNews::Move.new(refund["id"].as_s, MovementKind::REFUND, day(at), -cents(refund["amount_money"]), 0_i64, refund["payment_id"]?.try(&.as_s?))
    end

    private def sent(payout : JSON::Any, known : Set(String)) : ServiceNews::Sent
      id = payout["id"].as_s
      entries = known.includes?(id) ? [] of JSON::Any : pages("/v2/payouts/#{segment(id)}/payout-entries", "payout_entries", {} of String => String)
      returned, moved = entries.partition { |entry| entry["type"].as_s == "RETURNED_PAYOUT" }
      on = payout["arrival_date"]?.try(&.as_s?).try { |date| Time.parse_utc(date, "%F") } || day(payout["created_at"])
      status = payout["status"].as_s == "FAILED" ? PayoutStatus::FAILED : PayoutStatus::SENT
      ServiceNews::Sent.new(id, on, cents(payout["amount_money"]), status, moved.map { |entry| moved(entry) }, returned: returned.map { |entry| cents(entry["net_amount_money"]) })
    end

    private def moved(entry : JSON::Any) : ServiceNews::Move
      type, on = entry["type"].as_s, day(entry["effective_at"])
      gross, fee, net = {"gross", "fee", "net"}.map { |name| entry["#{name}_amount_money"]?.try { |money| cents(money) } || 0_i64 }
      about = entry["type_#{type.downcase}_details"]?.try(&.as_h?)
      payment = about.try(&.["payment_id"]?).try(&.as_s?)
      case type
      when "CHARGE"                  then ServiceNews::Move.new(payment || entry["id"].as_s, MovementKind::PAYMENT, on, gross, fee, payment)
      when "REFUND"                  then ServiceNews::Move.new(about.try(&.["refund_id"]?).try(&.as_s?) || entry["id"].as_s, MovementKind::REFUND, on, gross, fee, payment)
      when "DISPUTE", "OPEN_DISPUTE" then ServiceNews::Move.new(entry["id"].as_s, MovementKind::DISPUTE, on, gross, fee, payment)
      when .in?(FEES)                then ServiceNews::Move.new(entry["id"].as_s, MovementKind::FEE, on, 0_i64, -net)
      else                                ServiceNews::Move.new(entry["id"].as_s, MovementKind::OTHER, on, gross, fee, payment)
      end
    end

    private def payment(id : String) : JSON::Any?
      find("/v2/payments/#{segment(id)}").try(&.["payment"])
    end

    # Nil for what is not in this account, such as an order of one that was connected before.
    private def find(path : String) : JSON::Any?
      answer = Square.client.ask("GET", path, authorized)
      # Being let in nowhere raises `Locked` here.
      account if answer.status == 403
      read(answer) unless answer.status.in?(403, 404)
    end

    private def online(payment : JSON::Any) : OnlinePayment
      fees = payment["processing_fee"]?.try(&.as_a?)
      OnlinePayment.new(
        service: "square", outside_id: payment["id"].as_s, amount: cents(payment["total_money"]), on: day(payment["created_at"]),
        fee: fees.try { |parts| parts.sum(0_i64) { |part| cents(part["amount_money"]) } unless parts.empty? },
      )
    end

    # Only dollars: another currency would be counted as if it were.
    private def cents(money : JSON::Any) : Cents
      currency = (money["currency"]? || money["currency_code"]?).try(&.as_s?)
      raise Silent.new("Square sent #{currency || "no currency"} instead of dollars") unless currency == "USD"
      money["amount"].as_i64
    end

    private def day(instant : JSON::Any) : Day
      Dates.of(Time::Format::RFC_3339.parse(instant.as_s))
    end

    # More than any company has between two looks. Beyond it, something is wrong, and guessing would be worse than waiting.
    MOST_PAGES = 100

    private def pages(path : String, name : String, query : Hash(String, String)) : Array(JSON::Any)
      found, cursor = [] of JSON::Any, nil
      MOST_PAGES.times do
        asked = cursor ? query.merge({"cursor" => cursor}) : query
        answer = ask("GET", "#{path}?#{URI::Params.encode(asked)}")
        found.concat(answer[name]?.try(&.as_a?) || [] of JSON::Any)
        return found unless cursor = answer["cursor"]?.try(&.as_s?).presence
      end
      raise Silent.new("Square did not come to an end")
    end

    private def segment(id : String) : String
      URI.encode_path_segment(id)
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
      read Square.client.ask(method, path, authorized, body.try(&.to_json))
    end

    private def authorized : HTTP::Headers
      Square.headers("Bearer #{@keys.access}")
    end

    private def read(answer : Client::Answer) : JSON::Any
      return answer.body if answer.ok?
      raise Locked.new("Square does not let Northstar in any more. Connect it again.") if answer.status.in?(401, 403)
      raise Silent.new("Square answered #{answer.status}: #{answer.problem}")
    end
  end
end
