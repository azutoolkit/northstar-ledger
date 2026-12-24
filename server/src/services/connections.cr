require "azu/env"

module Northstar
  # The services a company can connect, and the keys to its accounts there.
  module Connections
    extend self

    # In the order in which they are offered.
    NAMES = PaymentService::NAMES.merge(BankService::NAMES)

    SECRET_CHANGED = "The server's own secret changed, so the keys cannot be read any more. Connect it again."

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
      case service
      when "square" then Square.app? != nil
      when "plaid"  then false
      else               true
      end
    end

    def seal(org_id : Int64, service : String, keys) : String
      Sealed.seal(keys.to_json, purpose(org_id, service))
    end

    # Whoever takes payments.
    def open(org_id : Int64, connection : Connection) : PaymentProvider
      provider(org_id, connection).as(PaymentProvider)
    end

    def bank(org_id : Int64, connection : Connection) : Bank
      provider(org_id, connection).as(Bank)
    end

    # Reads the news of a service from now on. Belongs in the transaction that connects.
    def begin_reading(books : Books, connection : Connection) : Nil
      connection.bank? ? BankSync.begin(books, connection) : ProviderSync.begin(books, connection)
    end

    def provider(org_id : Int64, connection : Connection) : Provider
      sealed = connection.sealed_keys || raise Provider::Locked.new("It is not connected.")
      keys = Sealed.open(sealed, purpose(org_id, connection.service))
      case connection.service
      when "square"  then Square.new(Square::Keys.from_json(keys), connection.place_id)
      when "paypal"  then PayPal.new(PayPal::Keys.from_json(keys))
      when "mercury" then Mercury.new(Mercury::Keys.from_json(keys), connection.place_id)
      else                raise "Unknown service: #{connection.service}"
      end
    rescue Sealed::Broken
      raise Provider::Locked.new(SECRET_CHANGED)
    end

    # Whether any company here still uses an account. One seller may keep books for each location, and giving back the access
    # of one would end it for all.
    def used?(service : String, account_id : String) : Bool
      DATABASE.with_connection(&.query_one(<<-SQL, service, account_id, as: Bool))
        SELECT EXISTS (SELECT 1 FROM connections WHERE service = $1 AND account_id = $2 AND status <> 'DISCONNECTED')
        SQL
    end

    # New keys for old ones, sealed.
    def renewed(org_id : Int64, connection : Connection) : String
      sealed = connection.sealed_keys || raise Provider::Locked.new("It is not connected.")
      keys = Square::Keys.from_json(Sealed.open(sealed, purpose(org_id, connection.service)))
      seal(org_id, connection.service, Square.renewed(keys))
    rescue Sealed::Broken
      raise Provider::Locked.new(SECRET_CHANGED)
    end

    # Notes that a service does not let us in any more, and tells the owners. Nobody is told twice.
    def lost(org_id : Int64, connection : Connection, why : Provider::Locked) : Nil
      Books.change(org_id) do |books|
        found = books.connection(connection.service)
        next unless found && found.live? && found.connected_at == connection.connected_at
        books.save_connection(found.copy_with(status: ConnectionStatus::BROKEN, problem: why.message, revision: found.revision + 1))
        books.people.each do |person|
          next unless person.owner?
          Outbox.add(org_id, Mailing::KIND, "reconnect-#{found.service}-#{found.revision}-#{person.id}", {letter: "reconnect", personId: person.id, service: found.service})
        end
      end
    end

    private def purpose(org_id : Int64, service : String) : String
      "connection #{org_id} #{service}"
    end
  end
end
