module Northstar
  # Looks every two minutes whether there are entries to bring to the accounting software.
  module EntryExport
    extend self

    KIND  = "export"
    PAUSE = 2.minutes
    # Keys that nobody uses for months end. Once a day keeps them.
    UNUSED = 1.day

    # Belongs in the transaction that connects. The work goes on until this very connection ends.
    def begin(books : Books, connection : Connection) : Nil
      return unless connection.live?
      key = "#{connection.service}-#{connection.connected_at.to_unix}-r#{connection.revision}"
      Outbox.add(books.org_id, KIND, key, {service: connection.service, connectedAt: connection.connected_at.to_unix.to_s})
    end

    def perform(item : WorkItem) : Time::Span?
      connection = Books.view(item.org_id, &.connection(item.input["service"].as_s))
      return unless connection && connection.live? && connection.connected_at.to_unix.to_s == item.input["connectedAt"].as_s
      due = connection.renew_at
      Connections::FreshKeys.of(item.org_id, connection) if due && due < Azu::Clock.now - UNUSED
      Exports::SendService.new(item.org_id, connection).call || PAUSE
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      PAUSE
    rescue ex : Connections::Provider::Locked
      connection.try { |lost| Connections.lost(item.org_id, lost, ex) }
      nil
    end
  end
end
