module Northstar
  # Commands already done.
  class Books
    def receipt(key : String) : Receipt?
      rows(:commands).where(key: key).first(as: Receipt)
    end

    def add_receipt(key : String, receipt : Receipt) : Nil
      DATABASE.insert.into(:commands).values(
        org_id: org_id, key: key, actor_id: receipt.actor_id, command: receipt.command, outcome: receipt.outcome, done_at: now,
      ).commit
    end
  end
end
