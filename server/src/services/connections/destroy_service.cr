require "./keeping"

module Northstar
  # Disconnects. The keys are deleted here whatever the service says, and given back there if it answers. Where an access
  # costs money, `LettingGo` keeps asking until it is over.
  class Connections::DestroyService
    include Connections::Keeping

    PATIENCE = 20.seconds

    def call(service : String) : Connections::DestroyResponse
      check_now
      finish_checkouts(service)
      unfinished, ending = 0, nil
      connection = change do |books|
        found = books.connection(service)
        Northstar.refuse("not_found", "This is not connected.") if found.nil? || found.status.disconnected?
        # Nobody can ask any more what became of them.
        left = books.open_checkouts(service: service)
        # At PayPal nothing is paid that Northstar does not collect.
        unfinished = left.count { |checkout| checkout.status.pending? || (checkout.status.open? && service != "paypal") }
        left.each { |checkout| books.save_checkout(checkout.copy_with(status: CheckoutStatus::ENDED)) }
        ending = found.sealed_keys.try { |keys| LettingGo.later(books.org_id, service, keys) } if LettingGo::SERVICES.includes?(service)
        books.save_connection(found.copy_with(
          sealed_keys: nil, status: ConnectionStatus::DISCONNECTED, problem: nil, renew_at: nil, revision: found.revision + 1,
        ))
        found
      end
      shown = Books.view(@member.org_id) { |books| Connections::ShowResponse.of(books, service) }
      Connections::DestroyResponse.new(
        connection: shown, revoked: ending ? LettingGo.now(@member.org_id, ending) : revoked?(connection), shared: Connections.used?(service, connection.account_id), unfinished: unfinished,
      )
    end

    # Records what was paid a moment ago, and closes the rest, as long as there are keys to do it with.
    private def finish_checkouts(service : String) : Nil
      open = Books.view(@member.org_id, &.open_checkouts(service: service))
      began = Azu::Clock.now
      open.each do |checkout|
        # Somebody waits for this. What is left is said in the answer.
        break if Azu::Clock.now - began > PATIENCE
        Checkouts::ConfirmService.new(@member.org_id).call(checkout.id, ending: true)
      rescue ex : Provider::Silent | Provider::Locked
        Outbox::Log.warn { "A checkout was left open on disconnecting: #{ex.message}" }
      end
    end

    private def revoked?(connection : Connection) : Bool
      give_back(Connections.provider(@member.org_id, connection), connection.service, connection.account_id)
    rescue Provider::Locked
      false
    end
  end
end
