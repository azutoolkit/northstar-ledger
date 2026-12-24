require "./keeping"

module Northstar
  # Disconnects. The keys are deleted here whatever the service says, and given back there if it answers.
  class Connections::DestroyService
    include Connections::Keeping

    def call(service : String) : Connections::DestroyResponse
      connection = change do |books|
        found = books.connection(service)
        Northstar.refuse("not_found", "This is not connected.") if found.nil? || found.status.disconnected?
        books.save_connection(found.copy_with(
          sealed_keys: nil, status: ConnectionStatus::DISCONNECTED, problem: nil, renew_at: nil, revision: found.revision + 1,
        ))
        found
      end
      shown = Books.view(@member.org_id) { |books| Connections::ShowResponse.of(books, service) }
      Connections::DestroyResponse.new(connection: shown, revoked: revoked?(connection))
    end

    private def revoked?(connection : Connection) : Bool
      Connections.open(@member.org_id, connection).revoke
    rescue Provider::Silent | Provider::Locked
      false
    end
  end
end
