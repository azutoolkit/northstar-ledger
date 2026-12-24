require "./performing"

module Northstar
  # `CommandEndpoint`, for what only an owner may do.
  module OwnerCommandEndpoint
    macro included
      include Performing
      humans_only!
      require_role :owner
      max_body_size 65_536
    end
  end
end
