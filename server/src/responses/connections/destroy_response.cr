module Northstar
  # `revoked` says whether the service gave up the access too. If not, somebody should do it there, unless it is `shared`:
  # another company here uses the same account. `unfinished` pages could not be closed, so somebody may still pay on them.
  value Connections::DestroyResponse, connection : Connections::ShowResponse, revoked : Bool, shared : Bool, unfinished : Int32
end
