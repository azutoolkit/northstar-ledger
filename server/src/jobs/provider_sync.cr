module Northstar
  # Asks a service every hour what is new: fees, refunds and payouts.
  module ProviderSync
    extend self

    KIND  = "service"
    PAUSE = 1.hour
    # Payouts change after they were made: the bank may send one back days later.
    LOOK_BACK = 14.days

    # Belongs in the transaction that connects. The work goes on until this very connection ends.
    def begin(books : Books, connection : Connection) : Nil
      return unless connection.live?
      key = "#{connection.service}-#{connection.connected_at.to_unix}-r#{connection.revision}"
      Outbox.add(books.org_id, KIND, key, {service: connection.service, connectedAt: connection.connected_at.to_unix.to_s})
    end

    def perform(item : WorkItem) : Time::Span?
      connection = Books.view(item.org_id, &.connection(item.input["service"].as_s))
      return unless connection && connection.live? && connection.connected_at.to_unix.to_s == item.input["connectedAt"].as_s
      connection = renewed(item.org_id, connection)
      finish_checkouts(item.org_id, connection)
      read(item.org_id, connection)
      PAUSE
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      10.minutes
    rescue ex : Connections::Provider::Locked
      connection.try { |lost| Connections.lost(item.org_id, lost, ex) }
      nil
    end

    # What was paid before goes first, or its payout would hold money that nobody knows.
    private def finish_checkouts(org_id : Int64, connection : Connection) : Nil
      open = Books.view(org_id, &.open_checkouts(service: connection.service))
      open.each { |checkout| Checkouts::ConfirmService.new(org_id).call(checkout.id) }
    end

    # What is new is asked with nothing locked, and written in one piece.
    private def read(org_id : Int64, connection : Connection) : Nil
      service, asked_at = connection.service, Azu::Clock.now
      known, without_fee, last = Books.view(org_id) do |books|
        {books.payouts_known(service), books.payments_without_fee(service), books.last_payout_on(service)}
      end
      # What a payout is made of may have begun with the payout before it, however long ago.
      since = {connection.synced_until || connection.began_at, last}.to_a.compact.min - LOOK_BACK
      since = {since, connection.began_at}.max
      news = Connections.open(org_id, connection).news(since, known, without_fee)
      Books.change(org_id) do |books|
        same = same(books, connection) || next
        Payouts::RecordService.new(books, Checkouts::ConfirmService::AGENT, books.now).call(service, news)
        books.save_connection(same.copy_with(synced_until: asked_at, worked_at: asked_at, revision: same.revision + 1))
      end
    end

    # Square's keys end after a while. The old ones work until then, so a renewal that fails now is tried again.
    private def renewed(org_id : Int64, connection : Connection) : Connection
      due = connection.renew_at
      return connection if due.nil? || due > Azu::Clock.now
      keys = Connections.renewed(org_id, connection)
      Books.change(org_id) do |books|
        same = same(books, connection) || next connection
        changed = same.copy_with(sealed_keys: keys, renew_at: Azu::Clock.now + Connections::Square::RENEWAL, revision: same.revision + 1)
        books.save_connection(changed)
        changed
      end
    end

    # Nil when somebody disconnected or connected again since.
    private def same(books : Books, connection : Connection) : Connection?
      now = books.connection(connection.service)
      now if now && now.live? && now.connected_at == connection.connected_at
    end
  end
end
