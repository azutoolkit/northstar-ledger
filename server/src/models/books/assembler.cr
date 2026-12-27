module Northstar
  value Books::LineRow, entry_id : String, account : String, debit : Cents, credit : Cents
  value Books::CreditRow, id : String, invoice_id : String, on : Day, amount : Cents, reason : String, entry_id : String

  # Reads documents together with their parts: one statement for each table, however many documents there are. They come in
  # the order they were added, and entries by their number.
  module Books::Assembler
    extend self

    def journal(org_id : Int64, ids : Enumerable(String)) : Array(JournalEntry)
      return [] of JournalEntry if ids.empty?
      lines = Records::JournalLine.among(org_id, ids, :entry_id).order(entry_id: :asc, line: :asc).all(as: LineRow).group_by(&.entry_id)
      Records::JournalEntry.among(org_id, ids).order(number: :asc).all(as: EntryRow).map do |entry|
        entry.with(lines[entry.id].map { |line| JournalLine.new(account: line.account, debit: line.debit, credit: line.credit) })
      end
    end

    def proposals(org_id : Int64, ids : Enumerable(String)) : Array(Proposal)
      return [] of Proposal if ids.empty?
      proposals = in_order(Records::Proposal.among(org_id, ids)).all(as: Proposal)
      # After them: a mail is written without the lock, and must not ask somebody who approves meanwhile.
      approvals = in_order(Records::ProposalApproval.among(org_id, ids, :proposal_id)).all(as: ApprovalRow).group_by(&.proposal_id)
      proposals.map do |proposal|
        given = approvals[proposal.id]?
        given ? proposal.copy_with(approvals: given.map(&.decision)) : proposal
      end
    end

    def invoices(org_id : Int64, ids : Enumerable(String)) : Array(Invoice)
      return [] of Invoice if ids.empty?
      payments = in_order(Records::InvoicePayment.among(org_id, ids, :invoice_id)).where(reversal_id: nil).all(as: PaymentRow).group_by(&.invoice_id)
      credits = in_order(Records::CreditNote.among(org_id, ids, :invoice_id)).all(as: CreditRow).group_by(&.invoice_id)
      in_order(Records::Invoice.among(org_id, ids)).all(as: Invoice).map do |invoice|
        invoice.copy_with(
          payments: (payments[invoice.id]? || [] of PaymentRow).map do |row|
            InvoicePayment.new(
              id: row.id, on: row.on, amount: row.amount, entry_id: row.entry_id, bank_line_id: row.bank_line_id,
              service: row.service, fee: row.fee, payout_id: row.payout_id,
            )
          end,
          credits: (credits[invoice.id]? || [] of CreditRow).map do |row|
            CreditNote.new(id: row.id, on: row.on, amount: row.amount, reason: row.reason, entry_id: row.entry_id)
          end,
        )
      end
    end

    def vendor_credits(org_id : Int64, ids : Enumerable(String)) : Array(VendorCredit)
      return [] of VendorCredit if ids.empty?
      uses = in_order(Records::VendorCreditUse.among(org_id, ids, :credit_id)).where(taken_back_on: nil).all(as: CreditUseRow).group_by(&.credit_id)
      refunds = in_order(Records::VendorCreditRefund.among(org_id, ids, :credit_id)).where(reversal_id: nil).all(as: CreditRefundRow).group_by(&.credit_id)
      in_order(Records::VendorCredit.among(org_id, ids)).all(as: VendorCredit).map do |credit|
        credit.copy_with(
          uses: (uses[credit.id]? || [] of CreditUseRow).map(&.use), refunds: (refunds[credit.id]? || [] of CreditRefundRow).map(&.refund),
        )
      end
    end

    def deposits(org_id : Int64, ids : Enumerable(String)) : Array(Deposit)
      return [] of Deposit if ids.empty?
      uses = in_order(Records::DepositUse.among(org_id, ids, :deposit_id)).where(reversal_id: nil).all(as: DepositUseRow).group_by(&.deposit_id)
      refunds = in_order(Records::DepositRefund.among(org_id, ids, :deposit_id)).where(reversal_id: nil).all(as: DepositRefundRow).group_by(&.deposit_id)
      in_order(Records::Deposit.among(org_id, ids)).all(as: Deposit).map do |deposit|
        deposit.copy_with(
          uses: (uses[deposit.id]? || [] of DepositUseRow).map(&.use), refunds: (refunds[deposit.id]? || [] of DepositRefundRow).map(&.refund),
        )
      end
    end

    private def in_order(rows)
      rows.order(position: :asc)
    end
  end
end
