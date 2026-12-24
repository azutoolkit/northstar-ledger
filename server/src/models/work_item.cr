module Northstar
  # Something to do after a change to the books. `Outbox.add` belongs in the transaction that makes the change.
  value WorkItem, id : Int64, org_id : Int64, kind : String, key : String, input : JSON::Any, attempts : Int32
end
