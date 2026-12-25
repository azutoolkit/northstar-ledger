module Northstar
  # What Plaid was asked for to pay one bill. While `asked_at` stands, nobody knows whether the payment was made.
  value PlaidTransferRow, run_id : String, bill_id : String, key : String, asked_at : Time?, authorization_id : String?, authorized_at : Time?,
    transfer_id : String?
end
