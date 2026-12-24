require "./keeping"

module Northstar
  # Asks a bank now, and not only at the next full hour.
  class Connections::RefreshService
    include Connections::Keeping

    def call(service : String) : Connections::ShowResponse
      Northstar.refuse("not_found", "This is not a bank.") unless BankService::NAMES.has_key?(service)
      connection = Books.view(@member.org_id, &.connection(service))
      Northstar.refuse("wrong_state", "This is not connected.") unless connection && connection.live?
      begin
        BankSync.read(@member.org_id, connection)
      rescue ex : Provider::Silent
        Outbox::Log.warn { ex.message }
        Northstar.refuse("wrong_state", "#{Connections::NAMES[service]} did not answer. Northstar tries again by itself.")
      rescue ex : Provider::Locked
        # The answer shows what is wrong.
        Connections.lost(@member.org_id, connection, ex)
      end
      Books.view(@member.org_id) { |books| Connections::ShowResponse.of(books, service) }
    end
  end
end
