module Northstar
  # Asks again and again what became of a checkout, until it is paid or over. A customer who never comes back has paid
  # all the same.
  module CheckoutWatching
    extend self

    KIND = "checkout"

    # Belongs in the transaction that opens it.
    def watch(books : Books, checkout : Checkout) : Nil
      Outbox.add(books.org_id, KIND, "watch-#{checkout.id}", {checkoutId: checkout.id})
    end

    # Looks at once when a document is owed another amount than somebody is about to pay.
    def look_again(books : Books, document : Invoice | DepositRequest) : Nil
      books.open_checkouts(SentDocument.of(document)).each do |checkout|
        next if checkout.amount == document.due || checkout.status.starting?
        Outbox.add(books.org_id, KIND, "look-#{checkout.id}-r#{document.revision}", {checkoutId: checkout.id, once: "yes"})
      end
    end

    # For a page that was given up. It is still open at the service, and somebody may have it in front of them.
    def close(books : Books, checkout : Checkout) : Nil
      Outbox.add(books.org_id, KIND, "close-#{checkout.id}", {checkoutId: checkout.id, once: "yes"}) if checkout.outside_id
    end

    # For a page nobody could ask about while its service was not connected, and that turned out to be half paid.
    def resume(books : Books, checkout : Checkout, connection : Connection) : Nil
      Outbox.add(books.org_id, KIND, "resume-#{checkout.id}-#{connection.connected_at.to_unix}", {checkoutId: checkout.id})
    end

    def perform(item : WorkItem) : Time::Span?
      id, once = item.input["checkoutId"].as_s, item.input["once"]? != nil
      checkout = Books.view(item.org_id, &.checkout(id)) || return
      connection = Books.view(item.org_id, &.connection(checkout.service))
      return if connection.nil? || connection.status.disconnected?
      # Nothing can be asked until somebody connects it again.
      return 1.hour unless connection.live?
      age = Azu::Clock.now - checkout.started_at
      standing = Checkouts::ConfirmService.new(item.org_id).call(id, ending: over?(checkout, connection, age, item.org_id))
      pause(age) if standing.in?(Connections::PaymentProvider::Standing::OPEN, Connections::PaymentProvider::Standing::PENDING) && !once
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      {1.minute, checkout.try { |asked| pause(Azu::Clock.now - asked.started_at) }}.to_a.compact.max
    rescue ex : Connections::Provider::Locked
      connection.try { |lost| Connections.lost(item.org_id, lost, ex) }
      1.hour
    end

    private def over?(checkout : Checkout, connection : Connection, age : Time::Span, org_id : Int64) : Bool
      checkout.status.ended? || age > Connections.open(org_id, connection).lasting
    end

    # Most pay within minutes, or not today.
    private def pause(age : Time::Span) : Time::Span
      return 10.seconds if age < 5.minutes
      return 1.minute if age < 1.hour
      age < 1.day ? 10.minutes : 1.hour
    end
  end
end
