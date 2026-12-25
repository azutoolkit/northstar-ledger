require "./bank_account"

module Northstar
  # What the company's bank tells it to write into its files.
  # `balanced_by` is the company's own account, for a bank that wants the file to take the money out as well.
  value BankFileSettings, bank_name : String, routing : String, origin_id : String, company_id : String,
    company_name : String, balanced_by : BankAccount?

  # A company gets another kind of batch than a person.
  value FilePayment, holder : String, account : BankAccount, business : Bool, amount : Cents, reference : String

  # `number` is that of the payment run, `created_at` hours and minutes like "0930", and `modifier` a letter that tells
  # files of one day apart.
  value BankFile, settings : BankFileSettings, number : Int32, created_on : Day, created_at : String, modifier : String,
    pay_on : Day, payments : Array(FilePayment)
end
