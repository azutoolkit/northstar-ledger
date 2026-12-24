module Northstar
  enum ConnectionStatus
    # Allowed, and somebody still has to say which place it is for.
    CHOOSING
    CONNECTED
    # The service does not accept our keys any more.
    BROKEN
    DISCONNECTED
  end
end
