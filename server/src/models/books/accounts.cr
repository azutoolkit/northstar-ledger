module Northstar
  # The company's own list of accounts.
  class Books
    @chart : Chart?

    def chart : Chart
      @chart ||= Chart.new(Records::Account.of(org_id).order(code: :asc).all(as: Account).map { |account| account.copy_with(retired: account.retired || nil) }.sort_by!(&.code))
    end

    def add_account(account : Account) : Nil
      Records::Account.add(
        org_id, code: account.code, name: account.name, category: account.category, normal_side: account.normal_side,
        purpose: account.purpose.try(&.to_s), retired: account.retired || false,
      )
      @chart = nil
    end

    def save_account(account : Account) : Nil
      Records::Account.change(org_id).set(name: account.name, retired: account.retired || false).where(code: account.code).commit
      @chart = nil
    end

    # Where it went in other software is forgotten too, or another account of this number would go there.
    def remove_account(code : String) : Nil
      Records::ExportAccount.change(org_id).set(outside_id: nil).where(account: code).commit
      Records::Account.remove(org_id).where(code: code).commit
      @chart = nil
    end

    # An account has a balance from its first entry on, also when that is zero again. A bill that was refused names one too.
    def account_named?(code : String) : Bool
      Queries::Accounts.named?(org_id, code)
    end

    def proposal_waits_with?(code : String) : Bool
      Queries::Accounts.on_pending_proposal?(org_id, code)
    end

    def draft_waits_with?(code : String) : Bool
      Queries::Accounts.on_draft?(org_id, code)
    end
  end
end
