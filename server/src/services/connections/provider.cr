module Northstar
  # What Northstar needs from a service that takes payments, whichever it is.
  abstract class Connections::Provider
    # It did not answer, or not in a way that makes sense. Asking again later may help.
    class Silent < Exception
    end

    # It does not accept our keys. Only somebody at the company can change that. The message is for them.
    class Locked < Exception
    end

    # Its page is still open although it was asked to close it. Somebody may still pay there.
    class StillOpen < Silent
    end

    # `places` is nil for a service that has none.
    record Account, id : String, name : String, places : Array(Place)?

    # Whose account the keys open. Raises `Locked` unless they allow everything that is needed.
    abstract def account : Account

    enum Standing
      OPEN
      # Somebody paid, and the money is not certain yet.
      PENDING
      PAID
      ENDED
    end

    record Started, outside_id : String, address : String, link_id : String? = nil
    record Look, standing : Standing, payments : Array(OnlinePayment)

    # Makes a page where the amount can be paid, once. Asked again for the same checkout, it answers the same page.
    # `back` is where the customer goes afterwards.
    abstract def start(checkout : Checkout, title : String, back : String) : Started

    # What became of it.
    abstract def look(checkout : Checkout) : Look

    # Takes the money of a customer who agreed, where that is a step of its own. Just before, `owed` says if it still may.
    def collect(checkout : Checkout, owed : Proc(Bool)) : Look
      look(checkout)
    end

    # Makes sure nobody can pay it any more, and answers what became of it: somebody may have paid just before. Raises
    # `StillOpen` if they still can.
    abstract def close(checkout : Checkout) : Look

    # How long a page can be handed out again.
    abstract def lasting : Time::Span

    # Everything new. `known` are payouts the books have, and `without_fee` payments whose fee is missing.
    abstract def news(since : Time, known : Set(String), without_fee : Array(String)) : ServiceNews

    # Gives up the access. False when the service has no way to.
    abstract def revoke : Bool
  end
end
