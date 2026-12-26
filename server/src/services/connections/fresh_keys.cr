module Northstar
  # Keys that work now. Each renewal ends the keys before it, so one at a time renews, and what it gets is kept before it is used.
  module Connections::FreshKeys
    extend self

    # Longer than a service may take to answer.
    LASTING  = 1.minute
    PATIENCE = 20.seconds
    PAUSE    = 300.milliseconds

    def of(org_id : Int64, connection : Connection) : Connection
      asked_at = Time.instant
      # A certificate ends too, and only a person can bring another.
      until connection.service == "netsuite" || fresh?(connection)
        return renew(org_id, connection) if claim(org_id, connection)
        raise Provider::Silent.new("#{NAMES[connection.service]}'s keys are being renewed for a long time") if asked_at.elapsed > PATIENCE
        sleep PAUSE
        connection = current(org_id, connection)
      end
      connection
    end

    private def fresh?(connection : Connection) : Bool
      due = connection.renew_at
      due.nil? || due > Azu::Clock.now
    end

    private def renew(org_id : Int64, connection : Connection) : Connection
      # Whoever renewed before may have been done between the look and the claim.
      connection = current(org_id, connection)
      return connection if fresh?(connection)
      sealed = Connections.renewed(org_id, connection)
      Books.change(org_id) do |books|
        now = same(books.connection(connection.service), connection)
        changed = now.copy_with(sealed_keys: sealed, renew_at: Azu::Clock.now + (connection.service == "xero" ? Xero::RENEWAL : QuickBooks::RENEWAL))
        books.save_connection(changed)
        changed
      end
    ensure
      Records::Connection.change(org_id).set(renewing_until: nil).where(service: connection.service).commit
    end

    private def claim(org_id : Int64, connection : Connection) : Bool
      now = Azu::Clock.now
      free = Records::Connection.change(org_id)
        .where(service: connection.service, connected_at: connection.connected_at, status: ConnectionStatus::CONNECTED.to_s)
        .where("(renewing_until IS NULL OR renewing_until < ?)", now)
      free.set(renewing_until: now + LASTING).commit.rows_affected == 1
    end

    private def current(org_id : Int64, connection : Connection) : Connection
      same(Books.view(org_id, &.connection(connection.service)), connection)
    end

    private def same(now : Connection?, before : Connection) : Connection
      raise Provider::Locked.new("It is not connected any more.") unless now && now.live? && now.connected_at == before.connected_at
      now
    end
  end
end
