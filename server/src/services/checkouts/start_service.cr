module Northstar
  # Opens a page where a customer pays what an invoice is owed, or what a deposit request asks for. The row is written first and the service asked after, so a
  # try that broke off is found and finished, and each has one open page at each service.
  class Checkouts::StartService
    def initialize(@org_id : Int64)
    end

    # Answers the address of the page.
    def call(document : SentDocument, service : String) : String
      checkout, connection, title = Books.change(@org_id) { |books| write_down(books, document, service) }
      if address = checkout.address
        return address
      end
      started = ask(connection, checkout, title)
      kept = Books.change(@org_id) { |books| keep(books, checkout.id, started) }
      return started.address if kept
      Northstar.refuse("stale", "This #{document.word} changed a moment ago. Look at it again.")
    end

    private def write_down(books : Books, document : SentDocument, service : String) : {Checkout, Connection, String}
      connection = books.connection(service)
      Northstar.refuse("wrong_state", "This cannot be paid here any more.") unless connection && connection.live?
      due, called = books.sent(document).try { |sent| {sent.due, sent.called} } || {0_i64, ""}
      Northstar.refuse("wrong_state", "Nothing is owed on this #{document.word}.") if due <= 0
      if books.open_checkouts(document).any?(&.status.pending?)
        Northstar.refuse("wrong_state", "A payment of this #{document.word} is being confirmed. Look again in a while.")
      end
      title = "#{document.word.capitalize} #{called} from #{books.organization.name}"
      {usable(books, document, due, connection) || start(books, document, due, service), connection, title}
    end

    private def start(books : Books, document : SentDocument, due : Cents, service : String) : Checkout
      checkout = Checkout.new(
        id: UUID.random.to_s, invoice_id: document.invoice_id, request_id: document.request_id, service: service, amount: due, status: CheckoutStatus::STARTING,
        outside_id: nil, link_id: nil, address: nil, started_at: books.now,
      )
      books.add_checkout(checkout)
      checkout
    end

    # The page that is open already, unless it asks for another amount or is too old. Then the watching closes it.
    private def usable(books : Books, document : SentDocument, due : Cents, connection : Connection) : Checkout?
      open = books.open_checkouts(document, connection.service).first? || return
      lasting = Connections.open(@org_id, connection).lasting
      return open if open.amount == due && open.started_at > books.now - lasting
      books.save_checkout(open.copy_with(status: CheckoutStatus::ENDED))
      CheckoutWatching.close(books, open)
      nil
    rescue Connections::Provider::Locked
      Northstar.refuse("wrong_state", "This cannot be paid here at the moment.")
    end

    private def ask(connection : Connection, checkout : Checkout, title : String) : Connections::PaymentProvider::Started
      Connections.open(@org_id, connection).start(checkout, title, "#{Letters.address}/i?paid=#{checkout.service}")
    rescue ex : Connections::Provider::Locked
      Connections.lost(@org_id, connection, ex)
      Northstar.refuse("wrong_state", "This cannot be paid here at the moment.")
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      Northstar.refuse("service_silent", "#{PaymentService::NAMES[connection.service]} did not answer. Try again in a moment.")
    end

    # False when it changed meanwhile. Nobody has seen the page, and it is closed again.
    private def keep(books : Books, id : String, started : Connections::PaymentProvider::Started) : Bool
      checkout = books.checkout(id) || raise "Checkout #{id} is gone"
      return checkout.status.open? if checkout.outside_id
      due = books.sent(checkout.document).try(&.due)
      wanted = checkout.status.starting? && due == checkout.amount
      open = checkout.copy_with(status: wanted ? CheckoutStatus::OPEN : CheckoutStatus::ENDED, outside_id: started.outside_id, link_id: started.link_id, address: started.address)
      books.save_checkout(open)
      wanted ? CheckoutWatching.watch(books, open) : CheckoutWatching.close(books, open)
      wanted
    end
  end
end
