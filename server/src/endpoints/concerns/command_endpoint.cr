require "./performing"

module Northstar
  # What every endpoint that changes the books shares: only people who keep the books may call it, the caller's session says who they are
  # and whose books these are, and the request carries a key that makes repeating it safe.
  module CommandEndpoint
    macro included
      include Performing
      humans_only!
      require_role :bookkeeper
      max_body_size 65_536
    end
  end
end
