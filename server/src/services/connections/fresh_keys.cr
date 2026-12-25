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
      DATABASE.with_connection(&.exec("UPDATE connections SET renewing_until = NULL WHERE org_id = $1 AND service = $2", org_id, connection.service))
    end

    private def claim(org_id : Int64, connection : Connection) : Bool
      now = Azu::Clock.now
      DATABASE.with_connection(&.exec(<<-SQL, org_id, connection.service, connection.connected_at, now, now + LASTING)).rows_affected == 1
        UPDATE connections SET renewing_until = $5
        WHERE org_id = $1 AND service = $2 AND connected_at = $3 AND status = 'CONNECTED' AND (renewing_until IS NULL OR renewing_until < $4)
        SQL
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
