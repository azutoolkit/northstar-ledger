module Northstar
  # Asks a bank every hour what is new, and lets the matching look at it.
  module BankSync
    extend self

    KIND  = "bank"
    AGENT = BankMatching::AGENT
    PAUSE = 1.hour
    # The first time, a bank needs a while to tell of the past.
    SOON = 5.minutes

    # Belongs in the transaction that connects. The work goes on until this very connection ends.
    def begin(books : Books, connection : Connection) : Nil
      return unless connection.live?
      key = "#{connection.service}-#{connection.connected_at.to_unix}-r#{connection.revision}"
      Outbox.add(books.org_id, KIND, key, {service: connection.service, connectedAt: connection.connected_at.to_unix.to_s})
    end

    def perform(item : WorkItem) : Time::Span?
      connection = Books.view(item.org_id, &.connection(item.input["service"].as_s))
      return unless connection && connection.live? && connection.connected_at.to_unix.to_s == item.input["connectedAt"].as_s
      read(item.org_id, connection) ? PAUSE : SOON
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      SOON
    rescue ex : Connections::Provider::Locked
      connection.try { |lost| Connections.lost(item.org_id, lost, ex) }
      nil
    end

    # What is new is asked with nothing locked. It is written in one piece with how far that was, so whatever comes
    # between adds nothing twice. Answers whether that was all.
    def read(org_id : Int64, connection : Connection) : Bool
      from = connection.reads_from || raise "A bank is connected without a first day"
      asked_at = Azu::Clock.now
      reading = Connections.bank(org_id, connection).read(from, connection.cursor)
      Books.change(org_id) do |books|
        same = same(books, connection) || next
        added = BankLines::ReceiveService.new(books, AGENT, books.now).call(same.service, "#{same.account_id}/#{same.place_id}", reading.news, from)
        BankMatching.ask(books) if added > 0
        books.save_connection(same.copy_with(cursor: reading.cursor, balance: reading.balance, worked_at: asked_at, revision: same.revision + 1))
      end
      reading.complete
    rescue ex : Refusal
      raise Connections::Provider::Locked.new(ex.message)
    end

    # Nil when somebody changed the connection since, or another worker was faster. What that one wrote may be newer.
    private def same(books : Books, connection : Connection) : Connection?
      now = books.connection(connection.service)
      now if now && now.live? && {now.connected_at, now.worked_at, now.place_id, now.cursor} == {connection.connected_at, connection.worked_at, connection.place_id, connection.cursor}
    end
  end
end
