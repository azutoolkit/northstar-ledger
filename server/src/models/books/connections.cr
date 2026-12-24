module Northstar
  # The accounts at services outside.
  class Books
    def connections : Array(Connection)
      rows(:connections).order(service: :asc).all(as: Connection)
    end

    def connection(service : String) : Connection?
      rows(:connections).where(service: service).first(as: Connection)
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
        DATABASE.update.table(:connections).set(**fields).where(org_id: org_id, service: connection.service).commit
      else
        DATABASE.insert.into(:connections).values(**fields, org_id: org_id, service: connection.service).commit
      end
    end
  end
end
