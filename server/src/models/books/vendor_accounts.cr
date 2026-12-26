module Northstar
  # Where vendors are paid.
  class Books
    # Those that wait or are in use.
    def vendor_accounts : Array(VendorAccount)
      standing_accounts.order(position: :asc).all(as: VendorAccount)
    end

    def vendor_account(vendor_id : String, status : VendorAccountStatus) : VendorAccount?
      standing_accounts.where(vendor_id: vendor_id, status: status.to_s).first(as: VendorAccount)
    end

    def add_vendor_account(account : VendorAccount, numbers : BankAccount) : Nil
      Records::VendorAccount.add(
        org_id, id: account.id, vendor_id: account.vendor_id, holder: account.holder, last4: account.last4,
        kind: account.kind.to_s, business: account.business, sealed_numbers: Sealed.seal(numbers.to_json, account.purpose(org_id)),
        status: account.status.to_s, entered_by: account.entered_by, entered_at: account.entered_at,
        confirmed_by: account.confirmed_by, confirmed_at: account.confirmed_at,
      )
    end

    def confirm_vendor_account(account : VendorAccount) : Nil
      Records::VendorAccount.change(org_id).where(id: account.id)
        .set(status: account.status.to_s, confirmed_by: account.confirmed_by, confirmed_at: account.confirmed_at).commit
    end

    # Its numbers go with it.
    def replace_vendor_account(account : VendorAccount) : Nil
      Records::VendorAccount.change(org_id).where(id: account.id).set(status: VendorAccountStatus::REPLACED.to_s, sealed_numbers: nil, sealed_plaid: nil).commit
    end

    def numbers_of(account : VendorAccount) : BankAccount
      sealed = Records::VendorAccount.of(org_id).query.select(:sealed_numbers).where(id: account.id).first(as: {sealed_numbers: String?}).try(&.[:sealed_numbers])
      BankAccount.from_json(Sealed.open(sealed || raise("Account #{account.id} is not in use any more"), account.purpose(org_id)))
    end

    private def standing_accounts : CQL::Query
      Records::VendorAccount.of(org_id).query
        .select(:id, :vendor_id, :holder, :last4, :kind, :business, :status, :entered_by, :entered_at, :confirmed_by, :confirmed_at)
        .where("status <> 'REPLACED'")
    end
  end
end
