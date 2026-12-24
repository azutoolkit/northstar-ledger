module Northstar
  struct SharedInvoices::PayRequest
    include Azu::Request
    getter token : String
    getter service : String
    validate token, presence: true, size: 1..128
    validate service, presence: true, size: 1..20
  end
end
