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

    def answer(asked : Asked) : {Int32, JSON::Any}
      return token(asked) if asked.path == "/v1/oauth2/token"
      return say(401, {error: "invalid_token"}) unless bearer(asked) == TOKEN
      case {asked.method, asked.path}
      when {"GET", "/v1/reporting/transactions"} then say(200, {transaction_details: [] of String, account_number: account, page: 1, total_items: 0, total_pages: 0})
      else                                            say(404, {name: "RESOURCE_NOT_FOUND"})
      end
    end

    private def token(asked : Asked) : {Int32, JSON::Any}
      return say(401, {error: "invalid_client"}) unless bearer(asked) == Base64.strict_encode("#{ID}:#{SECRET}")
      say(200, {access_token: TOKEN, token_type: "Bearer", expires_in: 32400, scope: scope})
    end
  end
end
