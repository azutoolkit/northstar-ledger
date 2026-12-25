module Northstar
  struct PaymentRuns::CreateRequest
    include Azu::Request
    # Chosen by whoever asks, so that asking again does not prepare another one.
    getter id : String
    getter way : PaymentWay
    getter payments : Array(Payable)
    validate id, match: /\A[A-Za-z0-9_-]{1,64}\z/
    validate payments, size: 0..200
  end
end
