require "./keeping"

module Northstar
  # Connects PayPal with the keys of an app the company made there.
  class Connections::CreateService
    include Connections::Keeping

    def call(client_id : String, secret : String) : Connections::ShowResponse
      check_now
      keys = PayPal::Keys.new(client_id.strip, secret.strip)
      keep("paypal", keys, PayPal.new(keys))
    end
  end
end
