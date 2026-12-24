require "base64"
require "./fake_service"

module Northstar::Specs
  # A business account at PayPal with an app in it.
  class FakePayPal < FakeService
    ID     = "spec-paypal-client"
    SECRET = "spec-paypal-secret"
    TOKEN  = "spec-paypal-token"

    property account = "PP#{Random::Secure.hex(4).upcase}"
    property scope = "https://uri.paypal.com/services/payments/realtimepayment https://uri.paypal.com/services/reporting/search/read"

    # Orders by their name, and everything that moved the balance.
    getter orders = {} of String => Hash(String, JSON::Any)
    getter history = [] of JSON::Any
    # What lies in the account.
    property balance = 0_i64
    # How many of a list come at once.
    property page = 500
    # What becomes of the next money that is collected.
    property outcome = "COMPLETED"
    @once = {} of String => JSON::Any

    def clear : Nil
      [orders, @once].each(&.clear)
      [history, asked].each(&.clear)
      @balance, @page, @outcome = 0_i64, 500, "COMPLETED"
    end

    # The customer agrees to pay. Nothing moves yet.
    def agree(id : String = orders.keys.last) : String
      orders[id]["status"] = JSON::Any.new("APPROVED")
      id
    end

    # Something becomes certain, or fails, days later.
    def settle(order : String, status : String, fee : Int64) : Nil
      capture(order, status, fee)
    end

    # Writes something into the list, as PayPal does.
    def happen(code : String, amount : Int64, fee : Int64 = 0_i64, id : String = "T#{Random::Secure.hex(6)}", about : String? = nil, at : Time = Time.utc, status = "S", currency = "USD") : String
      @balance += amount - fee if currency == "USD"
      history << JSON.parse({transaction_info: {
        transaction_id: id, transaction_event_code: code, transaction_initiation_date: at.to_s("%FT%T+0000"), transaction_status: status,
        transaction_amount: money(amount, currency), fee_amount: fee == 0 ? nil : money(-fee, currency), paypal_reference_id: about, ending_balance: money(@balance, currency),
      }.to_h.compact}.to_json)
      id
    end

    # The capture of an order, and the fee PayPal took.
    def captured(order : String) : JSON::Any
      orders[order]["purchase_units"][0]["payments"]["captures"][0]
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      return token(asked) if asked.path == "/v1/oauth2/token"
      return say(401, {error: "invalid_token"}) unless bearer(asked) == TOKEN
      case {asked.method, asked.path}
      when {"GET", "/v1/reporting/transactions"} then list(asked.query)
      when {"POST", "/v2/checkout/orders"}       then order(asked)
      else                                            one(asked)
      end
    end

    private def one(asked : Asked) : {Int32, JSON::Any}
      parts = asked.path.split('/')
      if parts[3]? == "payments" || parts[3]? == "captures"
        found = orders.keys.compact_map { |id| orders[id]["purchase_units"][0]["payments"]? ? captured(id) : nil }.find(&.["id"].==(parts.last))
        return found ? say(200, found) : say(404, {name: "RESOURCE_NOT_FOUND"})
      end
      id = parts[4]? || ""
      return say(404, {name: "RESOURCE_NOT_FOUND"}) unless order = orders[id]?
      return say(200, order) if asked.method == "GET"
      return say(422, {name: "UNPROCESSABLE_ENTITY", details: [{issue: "ORDER_ALREADY_CAPTURED"}]}) if order["status"] == "COMPLETED"
      return say(422, {name: "UNPROCESSABLE_ENTITY", details: [{issue: "ORDER_NOT_APPROVED"}]}) unless order["status"] == "APPROVED"
      if outcome == "DECLINED"
        order["status"] = JSON::Any.new("PAYER_ACTION_REQUIRED")
        return say(422, {name: "UNPROCESSABLE_ENTITY", details: [{issue: "INSTRUMENT_DECLINED"}]})
      end
      capture(id, outcome, 95_i64)
      order["status"] = JSON::Any.new("COMPLETED")
      say(201, order)
    end

    # Pending money has no fee yet, and is not in the list.
    private def capture(id : String, status : String, fee : Int64) : Nil
      unit = orders[id]["purchase_units"][0]
      amount = unit["amount"]
      breakdown = {gross_amount: amount, paypal_fee: money(fee)} unless status == "PENDING"
      name = unit.dig?("payments", "captures", 0, "id").try(&.as_s) || "C#{Random::Secure.hex(6)}"
      made = {id: name, status: status, amount: amount, custom_id: unit["custom_id"], create_time: Time.utc.to_s("%FT%TZ"), seller_receivable_breakdown: breakdown}.to_h.compact
      changed = unit.as_h.merge({"payments" => JSON.parse({captures: [made]}.to_json)})
      orders[id]["purchase_units"] = JSON.parse([changed].to_json)
      happen("T0006", (amount["value"].as_s.to_f * 100).round.to_i64, fee, id: name) if status == "COMPLETED"
    end

    # The same name gets the same order.
    private def order(asked : Asked) : {Int32, JSON::Any}
      made = @once[asked.headers["PayPal-Request-Id"]] ||= begin
        id = "O#{Random::Secure.hex(6)}"
        link = {href: "https://www.paypal.com/checkoutnow?token=#{id}", rel: "payer-action", method: "GET"}
        orders[id] = JSON.parse({id: id, status: "PAYER_ACTION_REQUIRED", purchase_units: asked.json["purchase_units"], links: [link]}.to_json).as_h
        JSON.parse(orders[id].to_json)
      end
      say(200, made)
    end

    private def list(query : URI::Params) : {Int32, JSON::Any}
      from, till = {"start_date", "end_date"}.map { |name| Time.parse_rfc3339(query[name]) }
      return say(400, {name: "INVALID_REQUEST"}) if till - from > 31.days
      found = history.select { |one| from <= Time.parse_iso8601(one["transaction_info"]["transaction_initiation_date"].as_s) <= till }
      number = query["page"]?.try(&.to_i) || 1
      shown = found.skip((number - 1) * page).first(page)
      say(200, {transaction_details: shown, account_number: account, page: number, total_items: found.size, total_pages: (found.size / page).ceil.to_i})
    end

    private def money(amount : Int64, currency : String = "USD")
      {currency_code: currency, value: "#{"-" if amount < 0}#{amount.abs // 100}.#{(amount.abs % 100).to_s.rjust(2, '0')}"}
    end

    private def token(asked : Asked) : {Int32, JSON::Any}
      return say(401, {error: "invalid_client"}) unless bearer(asked) == Base64.strict_encode("#{ID}:#{SECRET}")
      say(200, {access_token: TOKEN, token_type: "Bearer", expires_in: 32400, scope: scope})
    end
  end
end
