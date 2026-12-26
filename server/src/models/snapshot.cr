module Northstar
  # The totals are of everything. The lists that never stop growing hold only what matters now.
  value Snapshot, company : String, accounts : Array(Account), people : Array(Person), vendors : Array(Vendor), vendor_accounts : Array(VendorAccount), periods : Array(Period),
    policy : Policy, letterhead : Letterhead, journal : Array(JournalEntry), balances : Hash(String, Cents), last_entry : Int64,
    bills : Array(Bill), proposals : Array(Proposal), customers : Array(Customer), repeating : Array(RepeatingInvoice), invoices : Array(Invoice), last_invoice : Int32, bank_balance : Cents, bank_lines : Array(BankLine),
    card_batches : Array(CardBatch), bill_payments : Array(BillPayment), sweeps : Array(Sweep),
    ways : Array(String), payment_runs : Array(PaymentRun), last_run : Int32,
    payouts : Array(Payout), movements : Array(Movement), vendor_credits : Array(VendorCredit), deposits : Array(Deposit),
    deposit_requests : Array(DepositRequest), last_request : Int32, documents : Array(IncomingDocument),
    plaid : PlaidMoney? = nil, matching : Bool? = nil, export_trouble : ExportTrouble? = nil
end
