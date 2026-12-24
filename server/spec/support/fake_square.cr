require "./fake_service"

module Northstar::Specs
  # A seller at Square, and the app of whoever runs Northstar.
  class FakeSquare < FakeService
    APP    = "sq0idp-spec"
    SECRET = "spec-square-app-secret"

    # The tokens that work now.
    getter tokens = [] of String
    property merchant = "M-1"
    # Which ways to close a page do nothing, although Square says they worked.
    property stubborn = [] of String
    # What the seller has: id, currency and what it can do.
    property places = [{"L-1", "USD", "CREDIT_CARD_PROCESSING"}]
    # Pages to pay on by their order, payments by their name, and what else happened. Everything is as Square writes it.
    getter links = {} of String => JSON::Any
    getter payments = {} of String => JSON::Any
    getter refunds = [] of JSON::Any
    getter payouts = [] of JSON::Any
    getter entries = {} of String => Array(JSON::Any)
    # How many of a list come at once.
    property page = 100
    @codes = {} of String => Bool
    @keys = {} of String => String
    @closed = Set(String).new

    def clear : Nil
      [links, payments, entries, @keys].each(&.clear)
      [refunds, payouts, asked].each(&.clear)
      @closed.clear
      stubborn.clear
    end

    # A customer pays what the last page asks for. The fee comes when it is told to.
    def pay(order : String = links.keys.last, status : String = "COMPLETED", amount : Int64? = nil, at : Time = Time.utc) : String
      raise "Nobody can pay #{order} any more" if @closed.includes?(order)
      id = "pay-#{Random::Secure.hex(6)}"
      amount ||= links[order]["amount"].as_i64
      put(id, {id: id, status: status, order_id: order, created_at: at.to_rfc3339, amount_money: usd(amount), total_money: usd(amount)})
      id
    end

    def settle(id : String, status : String = "COMPLETED") : Nil
      put(id, payments[id].as_h.merge({"status" => JSON::Any.new(status)}))
    end

    def charge(id : String, fee : Int64) : Nil
      put(id, payments[id].as_h.merge({"processing_fee" => JSON.parse([{type: "INITIAL", amount_money: usd(fee)}].to_json)}))
    end

    def refund(payment : String, amount : Int64, status : String = "COMPLETED") : String
      id = "refund-#{Random::Secure.hex(6)}"
      refunds << JSON.parse({id: id, payment_id: payment, status: status, amount_money: usd(amount), created_at: Time.utc.to_rfc3339, updated_at: Time.utc.to_rfc3339}.to_json)
      id
    end

    # Entries are {type, gross, fee, details}. What arrives is their sum, unless told otherwise.
    def pay_out(moves : Array({String, Int64, Int64, Hash(String, String)}), amount : Int64? = nil, status : String = "SENT") : String
      id = "po-#{Random::Secure.hex(6)}"
      entries[id] = moves.map_with_index do |(type, gross, fee, details), index|
        JSON.parse({
          "id" => "#{id}-#{index}", "payout_id" => id, "effective_at" => Time.utc.to_rfc3339, "type" => type, "gross_amount_money" => coded(gross),
          "fee_amount_money" => coded(fee), "net_amount_money" => coded(gross - fee), "type_#{type.downcase}_details" => details,
        }.to_json)
      end
      amount ||= moves.sum(0_i64) { |(_, gross, fee, _)| gross - fee }
      payouts << JSON.parse({id: id, status: status, amount_money: coded(amount), created_at: Time.utc.to_rfc3339, arrival_date: Time.utc.to_s("%F")}.to_json)
      id
    end

    # The bank sent it back.
    def fail(payout : String) : Nil
      index = payouts.index! { |one| one["id"] == payout }
      payouts[index] = JSON.parse(payouts[index].as_h.merge({"status" => JSON::Any.new("FAILED")}).to_json)
    end

    def closed?(order : String = links.keys.last) : Bool
      @closed.includes?(order)
    end

    private def put(id : String, payment) : Nil
      payments[id] = JSON.parse(payment.to_json)
    end

    private def usd(amount : Int64)
      {amount: amount, currency: "USD"}
    end

    # Payouts call it by another name.
    private def coded(amount : Int64)
      {amount: amount, currency_code: "USD"}
    end

    # The seller allowed access, and the browser is on its way back with this.
    def allow : String
      "code-#{Random::Secure.hex(6)}".tap { |code| @codes[code] = true }
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      case {asked.method, asked.path}
      when {"POST", "/oauth2/token"}  then token(asked.json)
      when {"POST", "/oauth2/revoke"} then revoke(asked)
      else
        return say(401, {errors: [{code: "UNAUTHORIZED"}]}) unless tokens.includes?(bearer(asked))
        signed_in(asked)
      end
    end

    private def signed_in(asked : Asked) : {Int32, JSON::Any}
      case {asked.method, asked.path}
      when {"GET", "/v2/merchants/me"} then say(200, {merchant: {id: merchant, business_name: "Marsh Coffee", country: "US", status: "ACTIVE"}})
      when {"GET", "/v2/locations"}
        say(200, {locations: places.map { |id, currency, ability| {id: id, name: "Shop #{id}", currency: currency, status: "ACTIVE", capabilities: [ability]} }})
      when {"POST", "/v2/online-checkout/payment-links"} then link(asked.json)
      when {"GET", "/v2/refunds"}                        then list("refunds", refunds.select { |one| one["status"] == asked.query["status"]? }, asked)
      when {"GET", "/v2/payouts"}                        then list("payouts", payouts, asked)
      else                                                    one(asked)
      end
    end

    private def one(asked : Asked) : {Int32, JSON::Any}
      _, _, kind, id, rest = asked.path.split('/') + ["", ""]
      return close(rest) if asked.method == "DELETE" && id == "payment-links"
      found = payments[id]? if kind == "payments"
      return say(200, {payment: found}) if found
      return cancel(id, asked.json) if asked.method == "PUT" && kind == "orders"
      return list("payout_entries", entries[id], asked) if rest == "payout-entries"
      return say(404, {errors: [{code: "NOT_FOUND"}]}) unless kind == "orders" && links[id]?
      # Square writes the payments of an order as its tenders.
      tenders = payments.values.select(&.["order_id"].==(id)).map { |payment| {id: payment["id"], type: "CARD"} }
      say(200, {order: {id: id, location_id: "L-1", version: 4, state: @closed.includes?(id) ? "CANCELED" : "OPEN", tenders: (tenders unless tenders.empty?)}})
    end

    # The same key gets the same page.
    private def link(asked : JSON::Any) : {Int32, JSON::Any}
      order = @keys[asked["idempotency_key"].as_s] ||= "order-#{Random::Secure.hex(6)}"
      price = asked["quick_pay"]["price_money"]
      return say(400, {errors: [{code: "INVALID_CURRENCY"}]}) unless price["currency"] == "USD"
      links[order] ||= JSON.parse({amount: price["amount"], name: asked["quick_pay"]["name"], back: asked["checkout_options"]["redirect_url"]}.to_json)
      say(200, {payment_link: {id: "link-#{order}", order_id: order, url: "https://square.link/u/#{order}", version: 1}})
    end

    private def close(link : String) : {Int32, JSON::Any}
      order = link.lchop("link-")
      # What was paid stays paid.
      @closed << order unless payments.values.any?(&.["order_id"].==(order)) || stubborn.includes?("page")
      say(200, {id: link, cancelled_order_id: order})
    end

    private def cancel(id : String, asked : JSON::Any) : {Int32, JSON::Any}
      return say(400, {errors: [{code: "VERSION_MISMATCH"}]}) unless asked["order"] == {"location_id" => "L-1", "version" => 4, "state" => "CANCELED"}
      @closed << id unless stubborn.includes?("order")
      say(200, {order: {id: id}})
    end

    private def list(name : String, found : Array(JSON::Any), asked : Asked) : {Int32, JSON::Any}
      from = asked.query["cursor"]?.try(&.to_i) || 0
      rest = from + page < found.size ? (from + page).to_s : nil
      # An empty list is left out, as Square does it.
      return say(200, {} of String => String) if found.empty?
      say(200, {name => found[from, page], "cursor" => rest}.compact)
    end

    private def token(body : JSON::Any) : {Int32, JSON::Any}
      good = body["client_id"] == APP && body["client_secret"] == SECRET
      good &&= body["grant_type"] == "refresh_token" ? body["refresh_token"].as_s.starts_with?("renewal-") : !@codes.delete(body["code"].as_s).nil?
      return say(401, {error: "invalid_grant"}) unless good
      access = "access-#{Random::Secure.hex(12)}"
      tokens << access
      say(200, {access_token: access, refresh_token: "renewal-#{merchant}", merchant_id: merchant, expires_at: "2027-01-23T00:00:00Z", token_type: "bearer"})
    end

    private def revoke(asked : Asked) : {Int32, JSON::Any}
      return say(401, {errors: [{code: "UNAUTHORIZED"}]}) unless bearer(asked) == SECRET && tokens.delete(asked.json["access_token"].as_s)
      say(200, {success: true})
    end
  end
end
