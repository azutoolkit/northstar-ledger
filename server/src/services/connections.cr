require "azu/env"

module Northstar
  # The services a company can connect, and the keys to its accounts there.
  module Connections
    extend self

    # In the order in which they are offered.
    NAMES = PaymentService::NAMES.merge(BankService::NAMES).merge(AccountingService::NAMES)

    SECRET_CHANGED = "The server's own secret changed, so the keys cannot be read any more. Connect it again."

    # Play money, for trying things out. It must never reach real books, so production has none of it.
    def sandbox? : Bool
      Azu::Env.bool("PAYMENTS_SANDBOX", false)
    end

    # What only a test has: a stand-in at another address.
    def stand_in(service : String) : String?
      Azu::Env.fetch?("#{service.upcase}_URL")
    end

    # Square, Plaid, QuickBooks and Xero need an app of whoever runs Northstar. The others need something of the company itself.
    def offered?(service : String) : Bool
      case service
      when "square"     then Square.app? != nil
      when "plaid"      then Plaid.app? != nil
      when "quickbooks" then QuickBooks.app? != nil
      when "xero"       then Xero.app? != nil
      else                   true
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

    # The software that takes our entries, with keys that work now.
    def accounting(org_id : Int64, connection : Connection) : AccountingProvider
      provider(org_id, FreshKeys.of(org_id, connection)).as(AccountingProvider)
    end

    # Reads the news of a service from now on. Belongs in the transaction that connects.
    def begin_reading(books : Books, connection : Connection) : Nil
      case
      when connection.bank?       then BankSync.begin(books, connection)
      when connection.accounting? then EntryExport.begin(books, connection)
      else                             ProviderSync.begin(books, connection)
      end
    end

    def provider(org_id : Int64, connection : Connection) : Provider
      provider(org_id, connection.service, sealed(connection), connection.place_id)
    end

    def provider(org_id : Int64, service : String, sealed_keys : String, place_id : String? = nil) : Provider
      keys = opened(org_id, service, sealed_keys)
      case service
      when "square"     then Square.new(Square::Keys.from_json(keys), place_id)
      when "paypal"     then PayPal.new(PayPal::Keys.from_json(keys))
      when "plaid"      then Plaid.new(Plaid::Keys.from_json(keys), place_id)
      when "mercury"    then Mercury.new(Mercury::Keys.from_json(keys), place_id)
      when "quickbooks" then QuickBooks.new(QuickBooks::Keys.from_json(keys))
      when "xero"       then Xero.new(Xero::Keys.from_json(keys), place_id)
      when "netsuite"   then NetSuite.new(NetSuite::Keys.from_json(keys), place_id)
      else                   raise "Unknown service: #{service}"
      end
    end

    def plaid_keys(org_id : Int64, connection : Connection) : Plaid::Keys
      Plaid::Keys.from_json(opened(org_id, connection.service, sealed(connection)))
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
      keys = opened(org_id, connection.service, sealed(connection))
      new_keys = case connection.service
                 when "quickbooks" then QuickBooks.renewed(QuickBooks::Keys.from_json(keys))
                 when "xero"       then Xero.renewed(Xero::Keys.from_json(keys))
                 else                   Square.renewed(Square::Keys.from_json(keys))
                 end
      seal(org_id, connection.service, new_keys)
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

    private def sealed(connection : Connection) : String
      connection.sealed_keys || raise Provider::Locked.new("It is not connected.")
    end

    private def opened(org_id : Int64, service : String, sealed_keys : String) : String
      Sealed.open(sealed_keys, purpose(org_id, service))
    rescue Sealed::Broken
      raise Provider::Locked.new(SECRET_CHANGED)
    end

    private def purpose(org_id : Int64, service : String) : String
      "connection #{org_id} #{service}"
    end
  end
end
