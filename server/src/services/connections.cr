require "azu/env"

module Northstar
  # The services a company can connect, and the keys to its accounts there.
  module Connections
    extend self

    # Play money, for trying things out. It must never reach real books, so production has none of it.
    def sandbox? : Bool
      Azu::Env.bool("PAYMENTS_SANDBOX", false)
    end

    # What only a test has: a stand-in at another address.
    def stand_in(service : String) : String?
      Azu::Env.fetch?("#{service.upcase}_URL")
    end

    # Square needs an app of whoever runs Northstar. PayPal needs one of the company itself.
    def offered?(service : String) : Bool
      service != "square" || Square.app? != nil
    end

    def seal(org_id : Int64, service : String, keys) : String
      Sealed.seal(keys.to_json, purpose(org_id, service))
    end

    def open(org_id : Int64, connection : Connection) : Provider
      sealed = connection.sealed_keys || raise Provider::Locked.new("It is not connected.")
      keys = Sealed.open(sealed, purpose(org_id, connection.service))
      case connection.service
      when "square" then Square.new(Square::Keys.from_json(keys), connection.place_id)
      when "paypal" then PayPal.new(PayPal::Keys.from_json(keys))
      else               raise "Unknown service: #{connection.service}"
      end
    rescue Sealed::Broken
      raise Provider::Locked.new("The server's own secret changed, so the keys cannot be read any more.")
    end

    private def purpose(org_id : Int64, service : String) : String
      "connection #{org_id} #{service}"
    end
  end
end
