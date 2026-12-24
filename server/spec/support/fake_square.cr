require "./fake_service"

module Northstar::Specs
  # A seller at Square, and the app of whoever runs Northstar.
  class FakeSquare < FakeService
    APP    = "sq0idp-spec"
    SECRET = "spec-square-app-secret"

    # The tokens that work now.
    getter tokens = [] of String
    getter merchant = "M-#{Random::Secure.hex(4)}"
    # What the seller has: id, currency and what it can do.
    property places = [{"L-1", "USD", "CREDIT_CARD_PROCESSING"}]
    @codes = {} of String => Bool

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
      else say(404, {errors: [{code: "NOT_FOUND"}]})
      end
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
