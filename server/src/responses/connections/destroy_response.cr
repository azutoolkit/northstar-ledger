module Northstar
  # `revoked` says whether the service gave up the access too. If not, somebody should do it there.
  value Connections::DestroyResponse, connection : Connections::ShowResponse, revoked : Bool
end
