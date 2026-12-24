require "./books"
require "./incoming_documents"

module Northstar
  value LineRow, entry_id : String, account : String, debit : Cents, credit : Cents
  value CreditRow, id : String, invoice_id : String, on : Day, amount : Cents, reason : String, entry_id : String

  # Reads everything one organization has, as of one moment.
  module SnapshotReader
    extend self

    def read(org_id : Int64) : Snapshot
      DATABASE.transaction(isolation: :repeatable_read, read_only: true) { snapshot(org_id) } || raise "The books could not be read"
    end

    private def snapshot(org_id : Int64) : Snapshot
      organization = DATABASE.query.from(:organizations).where(id: org_id)
      row = organization.first!(as: OrganizationRow)
      Snapshot.new(
        company: row.name,
        people: in_order(org_id, :people).all(as: Person),
        vendors: in_order(org_id, :vendors).all(as: Vendor),
        periods: of(org_id, :accounting_periods).order(start_date: :asc).all(as: Period),
        policy: DATABASE.query.from(:organizations).where(id: org_id).first!(as: Policy),
        journal: journal(org_id),
        bills: in_order(org_id, :bills).all(as: Bill),
        proposals: proposals(org_id),
        customers: in_order(org_id, :customers).all(as: Customer),
        invoices: invoices(org_id),
        bank_opening: row.bank_opening,
        bank_lines: in_order(org_id, :bank_lines).all(as: BankLine),
        card_batches: in_order(org_id, :card_batches).all(as: CardBatch),
        bill_payments: in_order(org_id, :bill_payments).all(as: BillPayment),
        documents: unfinished_documents(org_id),
        matching: matching?(org_id),
      )
    end

    # Whether the worker is still looking at new bank lines. Nothing is said when it is not.
    private def matching?(org_id : Int64) : Bool?
      true if DATABASE.query.from(:job_outbox).select(:id).where(org_id: org_id, kind: "match", done_at: nil).first(as: Int64)
    end

    private def unfinished_documents(org_id : Int64) : Array(IncomingDocument)
      unfinished = [DocumentStatus::RECEIVED, DocumentStatus::FAILED].map(&.to_s)
      IncomingDocuments.summaries(in_order(org_id, :documents)).where(status: unfinished).all(as: IncomingDocument)
    end

    private def journal(org_id : Int64) : Array(JournalEntry)
      lines = of(org_id, :journal_lines).order(entry_id: :asc, line: :asc).all(as: LineRow).group_by(&.entry_id)
      of(org_id, :journal_entries).order(number: :asc).all(as: EntryRow).map do |entry|
        entry.with(lines[entry.id].map { |line| JournalLine.new(account: line.account, debit: line.debit, credit: line.credit) })
      end
    end

    private def proposals(org_id : Int64) : Array(Proposal)
      approvals = in_order(org_id, :proposal_approvals).all(as: ApprovalRow).group_by(&.proposal_id)
      in_order(org_id, :proposals).all(as: Proposal).map do |proposal|
        given = approvals[proposal.id]?
        given ? proposal.copy_with(approvals: given.map(&.decision)) : proposal
      end
    end

    private def invoices(org_id : Int64) : Array(Invoice)
      payments = in_order(org_id, :invoice_payments).where(reversal_id: nil).all(as: PaymentRow).group_by(&.invoice_id)
      credits = in_order(org_id, :credit_notes).all(as: CreditRow).group_by(&.invoice_id)
      in_order(org_id, :invoices).all(as: Invoice).map do |invoice|
        invoice.copy_with(
          payments: (payments[invoice.id]? || [] of PaymentRow).map do |row|
            InvoicePayment.new(id: row.id, on: row.on, amount: row.amount, entry_id: row.entry_id, bank_line_id: row.bank_line_id)
          end,
          credits: (credits[invoice.id]? || [] of CreditRow).map do |row|
            CreditNote.new(id: row.id, on: row.on, amount: row.amount, reason: row.reason, entry_id: row.entry_id)
          end,
        )
      end
    end

    private def of(org_id : Int64, table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: org_id)
    end

    private def in_order(org_id : Int64, table : Symbol) : CQL::Query
      of(org_id, table).order(position: :asc)
    end
  end
end
