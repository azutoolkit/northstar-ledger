module Northstar
  # Asks what became of a checkout, and writes it down. The customer's browser and the worker may do this at once, and as
  # often as they like: a payment is in the books once.
  class Checkouts::ConfirmService
    alias Standing = Connections::Provider::Standing

    AGENT = "agent-payments"

    def initialize(@org_id : Int64)
    end

    # For the customer who comes back. When a service does not answer, the worker asks it again later.
    def ask_about(invoice_id : String) : Nil
      Books.view(@org_id, &.open_checkouts(invoice_id)).each do |checkout|
        call(checkout.id)
      rescue ex : Connections::Provider::Silent | Connections::Provider::Locked
        Outbox::Log.warn { ex.message }
      end
    end

    # Raises what a `Provider` raises. `ending` closes the page if nobody has paid, also one that was given up already.
    def call(id : String, ending : Bool = false) : Standing
      checkout, connection, owed = Books.view(@org_id) { |books| read(books, id) }
      return settled(checkout) unless connection && connection.live? && checkout.outside_id
      return settled(checkout) unless checkout.status.open? || checkout.status.pending? || (checkout.status.ended? && ending)
      provider = Connections.open(@org_id, connection)
      look = ask(provider, checkout, wanted: owed && !ending)
      Books.change(@org_id) { |books| write_down(books, id, look) }
      look.standing
    end

    private def read(books : Books, id : String) : {Checkout, Connection?, Bool}
      checkout = books.checkout(id) || raise "There is no checkout #{id}"
      {checkout, books.connection(checkout.service), books.invoice(checkout.invoice_id).try(&.due) == checkout.amount}
    end

    private def settled(checkout : Checkout) : Standing
      case checkout.status
      in .paid?             then Standing::PAID
      in .pending?          then Standing::PENDING
      in .ended?            then Standing::ENDED
      in .starting?, .open? then Standing::OPEN
      end
    end

    # What is no longer owed is not collected, and its page is closed. A payment that came just before still counts.
    private def ask(provider : Connections::Provider, checkout : Checkout, wanted : Bool) : Connections::Provider::Look
      return provider.collect(checkout) if wanted
      provider.close(checkout)
      look = provider.look(checkout)
      look.standing.open? ? look.copy_with(standing: Standing::ENDED) : look
    end

    private def status(standing : Standing) : CheckoutStatus
      case standing
      in .paid?    then CheckoutStatus::PAID
      in .pending? then CheckoutStatus::PENDING
      in .open?    then CheckoutStatus::OPEN
      in .ended?   then CheckoutStatus::ENDED
      end
    end

    private def write_down(books : Books, id : String, look : Connections::Provider::Look) : Nil
      # Somebody else may have asked at the same time.
      checkout = books.checkout(id)
      return if checkout.nil? || checkout.status.paid?
      look.payments.each { |payment| Payouts::RecordService.new(books, AGENT, books.now).take(payment, checkout.invoice_id) }
      status = status(look.standing)
      # One that was given up may have a successor by now, so it does not come back.
      return if checkout.status.ended? && !status.paid?
      books.save_checkout(checkout.copy_with(status: status)) if status != checkout.status
    end
  end
end
