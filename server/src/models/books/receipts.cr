module Northstar
  # Commands already done.
  class Books
    def receipt(key : String) : Receipt?
      Records::Command.of(org_id).where(key: key).first(as: Receipt)
    end

    def add_receipt(key : String, receipt : Receipt) : Nil
      Records::Command.add(
        org_id, key: key, actor_id: receipt.actor_id, command: receipt.command, outcome: receipt.outcome, done_at: now)
    end
  end
end
