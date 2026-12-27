module Northstar
  # The accounts at services outside.
  class Books
    def connections : Array(Connection)
      Records::Connection.of(org_id).order(service: :asc).all(as: Connection)
    end

    def connection(service : String) : Connection?
      Records::Connection.of(org_id).where(service: service).first(as: Connection)
    end

    # The bank whose lines come in by themselves.
    def bank_connection : Connection?
      connections.find { |one| one.bank? && !one.status.disconnected? }
    end

    def save_connection(connection : Connection) : Nil
      fields = {
        account_id: connection.account_id, account_name: connection.account_name, place_id: connection.place_id, places: json(connection.places),
        sealed_keys: connection.sealed_keys, status: connection.status.to_s, problem: connection.problem, connected_by: connection.connected_by,
        connected_at: connection.connected_at, began_at: connection.began_at, renew_at: connection.renew_at, worked_at: connection.worked_at,
        synced_until: connection.synced_until, reads_from: connection.reads_from, cursor: connection.cursor, balance_cents: connection.balance,
        revision: connection.revision,
      }
      if connection(connection.service)
        Records::Connection.change(org_id).set(**fields).where(service: connection.service).commit
      else
        Records::Connection.add(org_id, **fields, service: connection.service)
      end
    end
  end
end
