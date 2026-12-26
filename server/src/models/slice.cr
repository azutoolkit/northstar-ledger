module Northstar
  # The lists that never stop growing, or a part of them.
  value Slice, journal : Array(JournalEntry), bills : Array(Bill), proposals : Array(Proposal), invoices : Array(Invoice),
    bank_lines : Array(BankLine), card_batches : Array(CardBatch), bill_payments : Array(BillPayment),
    sweeps : Array(Sweep), payouts : Array(Payout), movements : Array(Movement), vendor_credits : Array(VendorCredit), deposits : Array(Deposit),
    deposit_requests : Array(DepositRequest)
end
