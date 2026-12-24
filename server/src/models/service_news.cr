module Northstar
  # What happened at a service since it was last asked. Amounts are as in a `Movement`: before the fee, below zero when
  # they went away.
  record ServiceNews, moves : Array(Move), payouts : Array(Sent), fees : Hash(String, Cents) do
    # `payment_id` is the payment it is about. For a PAYMENT that is itself.
    record Move, outside_id : String, kind : MovementKind, on : Day, amount : Cents, fee : Cents, payment_id : String? = nil

    # `left` is what stayed at the service, or nil when that follows from what is in it. `returned` are amounts of earlier
    # payouts that the bank sent back, and that go out again with this one. `late` are older moves, which count if they are
    # in the books and in no payout.
    record Sent, outside_id : String, on : Day, amount : Cents, status : PayoutStatus, moves : Array(Move), left : Cents? = 0_i64,
      returned : Array(Cents) = [] of Northstar::Cents, late : Array(Move) = [] of Northstar::ServiceNews::Move
  end
end
