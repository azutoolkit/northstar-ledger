module Northstar
  # Commands name the version of the thing they saw. If it has changed since, they are refused as `stale`.
  struct RevisionRequest
    include Azu::Request
    getter revision : Int32
    validate revision, gte: 0
  end
end
