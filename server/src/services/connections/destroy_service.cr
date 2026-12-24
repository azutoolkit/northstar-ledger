require "./keeping"

module Northstar
  # Disconnects. The keys are deleted here whatever the service says, and given back there if it answers.
  class Connections::DestroyService
    include Connections::Keeping

    def call(service : String) : Connections::DestroyResponse
      check_now
      finish_checkouts(service)
      connection = change do |books|
        found = books.connection(service)
        # Nobody can ask any more what became of them.
        books.open_checkouts(service: service).each { |checkout| books.save_checkout(checkout.copy_with(status: CheckoutStatus::ENDED)) }
        Northstar.refuse("not_found", "This is not connected.") if found.nil? || found.status.disconnected?
        books.save_connection(found.copy_with(
          sealed_keys: nil, status: ConnectionStatus::DISCONNECTED, problem: nil, renew_at: nil, revision: found.revision + 1,
        ))
        found
      end
      shown = Books.view(@member.org_id) { |books| Connections::ShowResponse.of(books, service) }
      Connections::DestroyResponse.new(connection: shown, revoked: revoked?(connection))
    end

    # Records what was paid a moment ago, and closes the rest, as long as there are keys to do it with.
    private def finish_checkouts(service : String) : Nil
      open = Books.view(@member.org_id, &.open_checkouts(service: service))
      open.each { |checkout| Checkouts::ConfirmService.new(@member.org_id).call(checkout.id, ending: true) }
    rescue ex : Provider::Silent | Provider::Locked
      Outbox::Log.warn { "Checkouts were left open on disconnecting: #{ex.message}" }
    end

    private def revoked?(connection : Connection) : Bool
      Connections.open(@member.org_id, connection).revoke
    rescue Provider::Silent | Provider::Locked
      false
    end
  end
end
