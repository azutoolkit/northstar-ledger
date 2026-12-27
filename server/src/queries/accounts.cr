module Northstar
  # Accounts that are named inside the JSON of a document.
  module Queries::Accounts
    extend self

    CHARGED = "(account = $2 OR split @> jsonb_build_array(jsonb_build_object('account', $2::text)))"
    BILLED  = "items @> jsonb_build_array(jsonb_build_object('account', $2::text))"

    # An account has a balance from its first entry on, also when that is zero again. A bill that was refused names one too.
    def named?(org_id : Int64, code : String) : Bool
      Queries.any?(org_id, <<-SQL, code)
        SELECT 1 FROM account_balances WHERE org_id = $1 AND account = $2
        UNION ALL SELECT 1 FROM proposals WHERE org_id = $1 AND #{CHARGED}
        UNION ALL SELECT 1 FROM invoices WHERE org_id = $1 AND #{BILLED}
        UNION ALL SELECT 1 FROM repeating_invoices WHERE org_id = $1 AND #{BILLED}
        LIMIT 1
        SQL
    end

    def on_pending_proposal?(org_id : Int64, code : String) : Bool
      Queries.any?(org_id, "SELECT 1 FROM proposals WHERE org_id = $1 AND status = 'PENDING' AND #{CHARGED} LIMIT 1", code)
    end

    def on_draft?(org_id : Int64, code : String) : Bool
      Queries.any?(org_id, "SELECT 1 FROM invoices WHERE org_id = $1 AND state = 'DRAFT' AND #{BILLED} LIMIT 1", code)
    end
  end
end
