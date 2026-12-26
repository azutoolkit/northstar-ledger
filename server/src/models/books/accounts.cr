module Northstar
  # The company's own list of accounts.
  class Books
    @chart : Chart?

    def chart : Chart
      @chart ||= Chart.new(rows(:accounts).order(code: :asc).all(as: Account).map { |account| account.copy_with(retired: account.retired || nil) }.sort_by!(&.code))
    end

    def add_account(account : Account) : Nil
      DATABASE.insert.into(:accounts).values(
        org_id: org_id, code: account.code, name: account.name, category: account.category, normal_side: account.normal_side,
        purpose: account.purpose.try(&.to_s), retired: account.retired || false,
      ).commit
      @chart = nil
    end

    def save_account(account : Account) : Nil
      DATABASE.update.table(:accounts).set(name: account.name, retired: account.retired || false).where(org_id: org_id, code: account.code).commit
      @chart = nil
    end

    # Where it went in other software is forgotten too, or another account of this number would go there.
    def remove_account(code : String) : Nil
      DATABASE.with_connection(&.exec("UPDATE export_accounts SET outside_id = NULL WHERE org_id = $1 AND account = $2", org_id, code))
      DATABASE.delete.from(:accounts).where(org_id: org_id, code: code).commit
      @chart = nil
    end

    # An account has a balance from its first entry on, also when that is zero again. A bill that was refused names one too.
    def account_named?(code : String) : Bool
      any?(<<-SQL, code)
        SELECT 1 FROM account_balances WHERE org_id = $1 AND account = $2
        UNION ALL SELECT 1 FROM proposals WHERE org_id = $1 AND #{CHARGED}
        UNION ALL SELECT 1 FROM invoices WHERE org_id = $1 AND #{BILLED}
        UNION ALL SELECT 1 FROM repeating_invoices WHERE org_id = $1 AND #{BILLED}
        LIMIT 1
        SQL
    end

    def proposal_waits_with?(code : String) : Bool
      any?("SELECT 1 FROM proposals WHERE org_id = $1 AND status = 'PENDING' AND #{CHARGED} LIMIT 1", code)
    end

    def draft_waits_with?(code : String) : Bool
      any?("SELECT 1 FROM invoices WHERE org_id = $1 AND state = 'DRAFT' AND #{BILLED} LIMIT 1", code)
    end

    CHARGED = "(account = $2 OR split @> jsonb_build_array(jsonb_build_object('account', $2::text)))"
    BILLED  = "items @> jsonb_build_array(jsonb_build_object('account', $2::text))"
  end
end
