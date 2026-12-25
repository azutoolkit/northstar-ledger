module Northstar
  # What Northstar needs from every service a company connects.
  abstract class Connections::Provider
    # It did not answer, or not in a way that makes sense. Asking again later may help.
    class Silent < Exception
    end

    # It took no more requests, and did nothing. `pause` is how long it wants to be left alone, if it said so.
    class Busy < Silent
      getter pause : Time::Span?

      def initialize(message : String, @pause)
        super(message)
      end
    end

    # It does not accept our keys. Only somebody at the company can change that. The message is for them.
    class Locked < Exception
    end

    # `places` is nil for a service that has none.
    record Account, id : String, name : String, places : Array(Place)?

    # Whose account the keys open. Raises `Locked` unless they allow everything that is needed.
    abstract def account : Account

    # Gives up the access. False when the service has no way to.
    abstract def revoke : Bool

    private def segment(id : String) : String
      URI.encode_path_segment(id)
    end
  end
end
