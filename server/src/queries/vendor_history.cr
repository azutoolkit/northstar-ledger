module Northstar
  # What a vendor sent before.
  module Queries::VendorHistory
    extend self

    NEWEST_BILL = %(bill_date DESC, id COLLATE "C" DESC)

    # The last bills that count, the newest first. One from the opening balances may be the rest of a larger bill, so it
    # says nothing about what is usual.
    def recent_bills(org_id : Int64, vendor_id : String, most : Int32) : Array(Bill)
      Queries.all(org_id, <<-SQL, vendor_id, most, as: Bill)
        SELECT * FROM bills WHERE org_id = $1 AND vendor_id = $2 AND NOT voided AND opening IS NULL ORDER BY #{NEWEST_BILL} LIMIT $3
        SQL
    end

    # The credits somebody typed in since then.
    def credits_typed_since(org_id : Int64, vendor_id : String, from : Time) : Cents
      Queries.one(org_id, <<-SQL, vendor_id, from, as: Int64)
        SELECT COALESCE(sum(credit.amount_cents), 0)::bigint FROM vendor_credits credit
        JOIN journal_entries entry ON entry.org_id = credit.org_id AND entry.id = credit.entry_id
        WHERE credit.org_id = $1 AND credit.vendor_id = $2 AND NOT credit.voided AND credit.proposal_id IS NULL AND entry.posted_at > $3
        SQL
    end
  end
end
