module Northstar
  # Reads the accounts there. A command may not ask a service, so what it answers is kept.
  class Exports::RefreshService
    include Connections::Keeping

    def call : Exports::ShowResponse
      connection = connected
      read(connection, asking(connection.service) { Connections.accounting(@member.org_id, connection).accounts })
      Books.view(@member.org_id) { |books| Exports::ShowService.new(books).call }
    rescue ex : Refusal
      # The answer shows what is wrong.
      connection.try { |lost| Connections.lost(@member.org_id, lost, Connections::Provider::Locked.new(ex.message)) } if ex.code == "not_connected"
      raise ex
    end

    private def connected : Connection
      check_now
      connection = Books.view(@member.org_id, &.accounting_connection)
      Northstar.refuse("wrong_state", "No accounting software is connected.") unless connection && connection.live?
      connection
    end

    private def read(connection : Connection, choices : Array(OutsideAccount)) : Nil
      change do |books|
        now = books.connection(connection.service)
        Northstar.refuse("stale", "This changed while you were looking. Review it again.") unless now && now.live? && now.connected_at == connection.connected_at
        export = books.export_of(now) || Export.new(
          id: Random::Secure.hex(8), service: now.service, company_id: Export.company_of(now), company_name: "", choices: choices, read_at: books.now,
          first_day: nil, opening: false, started_by: nil, started_at: nil, revision: 0,
        )
        books.save_export(export.copy_with(company_name: Export.name_of(now), choices: choices, read_at: books.now, revision: export.revision + 1))
      end
    end
  end
end
