module Northstar
  enum SalesDocumentStatus
    RECEIVED
    # Read, and for a person to check. It stays until somebody says they are done with it.
    READY
    FAILED
    DONE
  end
end
