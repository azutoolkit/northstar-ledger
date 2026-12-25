module Northstar
  # The settings as an owner may see them: only the end of the company's own account.
  value BankFileShown, bank_name : String, routing : String, origin_id : String, company_id : String, company_name : String,
    balanced_last4 : String?, saved_by : String, saved_at : Time
end
