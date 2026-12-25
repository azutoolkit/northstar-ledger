module Northstar
  # Without an entry, all that were refused.
  struct Exports::RetryRequest
    include Azu::Request
    @[JSON::Field(key: "entryId")]
    getter entry_id : String?
  end
end
