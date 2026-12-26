module Northstar
  value Books::LineRow, entry_id : String, account : String, debit : Cents, credit : Cents
  value Books::CreditRow, id : String, invoice_id : String, on : Day, amount : Cents, reason : String, entry_id : String
  value Books::BalanceRow, account : String, balance : Cents

  # Reads one organization's books for the interface, each time as of one moment.
  module Books::SnapshotReader
    extend self

    # The part that matters now.
    def read(org_id : Int64) : Snapshot
      consistently do
        books = Books.view(org_id, &.itself)
        periods = books.periods
        selection = Selection.new(org_id)
        selection.add_open_work(books.now, periods.find(&.status.open?))
        snapshot(books, periods, slice(org_id, selection), books.now - Books::PAYMENTS_AT_HAND)
      end
    end

    # Everything, however much it is. For checks and specs: no route answers with this.
    def read_all(org_id : Int64) : Snapshot
      consistently do
        books = Books.view(org_id, &.itself)
        selection = Selection.new(org_id)
        Selection::List.each { |list| selection.add(list, "TRUE") }
        snapshot(books, books.periods, slice(org_id, selection), Time::UNIX_EPOCH)
      end
    end

    # The rows of a list after a place, and all their drawers show.
    def page(org_id : Int64, history : History, after : Place?) : HistoryPage
      consistently do
        places = history.places(org_id, after)
        page = places.first(Books::History::PAGE_SIZE)
        selection = Selection.new(org_id)
        selection.add_in_full(history.list, page.map(&.id))
        HistoryPage.new(rows: slice(org_id, selection), next: places.size > page.size ? page.last.to_s : nil)
      end
    end

    # One document, with all its drawer shows.
    def one(org_id : Int64, list : Selection::List, id : String) : Slice
      consistently do
        selection = Selection.new(org_id)
        selection.add_in_full(list, [id])
        Northstar.refuse("not_found", "There is no such thing in these books.") unless selection.chosen[list].includes?(id)
        slice(org_id, selection)
      end
    end

    def search(org_id : Int64, text : String) : Slice
      consistently do
        selection = Selection.new(org_id)
        Search.find(org_id, text, into: selection)
        slice(org_id, selection)
      end
    end

    def activity(org_id : Int64) : Array(MonthActivity)
      consistently { Activity.read(org_id, Books.view(org_id, &.now)) }
    end

    def totals(org_id : Int64, from : Day, to : Day) : SpanTotals
      consistently { Totals.read(org_id, from, to) }
    end

    def aging(org_id : Int64, side : String, on : Day) : Aging
      consistently { AgingReport.read(org_id, side, on) }
    end

    def customer_statement(org_id : Int64, customer_id : String, from : Day, to : Day) : CustomerStatement
      consistently { CustomerAccount.read(Books.view(org_id, &.itself), customer_id, from, to) }
    end

    def vendor_totals(org_id : Int64, year : Int32) : VendorTotals
      consistently { VendorPaid.totals(org_id, year) }
    end

    def vendor_payments(org_id : Int64, vendor_id : String, year : Int32) : VendorPayments
      VendorPaid.payments(org_id, vendor_id, year)
    end

    private def consistently(& : -> T) : T forall T
      DATABASE.transaction(isolation: :repeatable_read, read_only: true) { yield } || raise "The books could not be read"
    end

    private def snapshot(books : Books, periods : Array(Period), slice : Slice, since : Time) : Snapshot
      org_id = books.org_id
      Snapshot.new(
        company: books.organization.name,
        accounts: books.chart.to_a,
        people: books.people,
        vendors: books.vendors,
        vendor_accounts: books.vendor_accounts,
        periods: periods,
        policy: books.policy,
        letterhead: books.letterhead,
        journal: slice.journal,
        balances: of(org_id, :account_balances).all(as: BalanceRow).to_h { |row| {row.account, row.balance} },
        last_entry: books.last_entry_number,
        bills: slice.bills,
        proposals: slice.proposals,
        customers: books.customers,
        repeating: books.repeating_invoices,
        invoices: slice.invoices,
        last_invoice: books.last_invoice_number || 0,
        bank_balance: books.organization.bank_balance,
        bank_lines: slice.bank_lines,
        card_batches: slice.card_batches,
        bill_payments: slice.bill_payments,
        sweeps: slice.sweeps,
        plaid: books.plaid_money,
        ways: books.ways,
        payment_runs: books.payment_runs(since),
        last_run: books.last_run_number,
        payouts: slice.payouts,
        movements: slice.movements,
        vendor_credits: slice.vendor_credits,
        deposits: slice.deposits,
        deposit_requests: slice.deposit_requests,
        last_request: books.last_request_number,
        documents: unfinished_documents(org_id),
        matching: matching?(org_id),
        export_trouble: Exports::Trouble.of(books),
      )
    end

    # Whether the worker is still looking at new bank lines. Nothing is said when it is not.
    private def matching?(org_id : Int64) : Bool?
      true if DATABASE.query.from(:job_outbox).select(:id).where(org_id: org_id, kind: "match", done_at: nil).first(as: Int64)
    end

    private def unfinished_documents(org_id : Int64) : Array(IncomingDocument)
      unfinished = [DocumentStatus::RECEIVED, DocumentStatus::FAILED].map(&.to_s)
      IncomingDocuments.summaries(in_order(of(org_id, :documents))).where(status: unfinished).all(as: IncomingDocument)
    end

    private def slice(org_id : Int64, selection : Selection) : Slice
      ids = selection.chosen
      Slice.new(
        journal: journal(org_id, ids[Selection::List::Journal]),
        bills: in_order(among(org_id, :bills, ids[Selection::List::Bills])).all(as: Bill),
        proposals: proposals(org_id, ids[Selection::List::Proposals]),
        invoices: invoices(org_id, ids[Selection::List::Invoices]),
        bank_lines: in_order(among(org_id, :bank_lines, ids[Selection::List::BankLines])).all(as: BankLine),
        card_batches: in_order(among(org_id, :card_batches, ids[Selection::List::CardBatches])).all(as: CardBatch),
        bill_payments: in_order(among(org_id, :bill_payments, ids[Selection::List::BillPayments])).where(reversal_id: nil).all(as: BillPayment),
        sweeps: in_order(among(org_id, :sweeps, ids[Selection::List::Sweeps])).all(as: Sweep),
        payouts: in_order(among(org_id, :payouts, ids[Selection::List::Payouts])).all(as: Payout),
        movements: in_order(among(org_id, :movements, ids[Selection::List::Movements])).all(as: Movement),
        vendor_credits: vendor_credits(org_id, ids[Selection::List::VendorCredits]),
        deposits: deposits(org_id, ids[Selection::List::Deposits]),
        deposit_requests: in_order(among(org_id, :deposit_requests, ids[Selection::List::DepositRequests])).all(as: DepositRequest),
      )
    end

    private def journal(org_id : Int64, ids : Set(String)) : Array(JournalEntry)
      lines = among(org_id, :journal_lines, ids, "entry_id").order(entry_id: :asc, line: :asc).all(as: LineRow).group_by(&.entry_id)
      among(org_id, :journal_entries, ids).order(number: :asc).all(as: EntryRow).map do |entry|
        entry.with(lines[entry.id].map { |line| JournalLine.new(account: line.account, debit: line.debit, credit: line.credit) })
      end
    end

    private def proposals(org_id : Int64, ids : Set(String)) : Array(Proposal)
      approvals = in_order(among(org_id, :proposal_approvals, ids, "proposal_id")).all(as: ApprovalRow).group_by(&.proposal_id)
      in_order(among(org_id, :proposals, ids)).all(as: Proposal).map do |proposal|
        given = approvals[proposal.id]?
        given ? proposal.copy_with(approvals: given.map(&.decision)) : proposal
      end
    end

    private def invoices(org_id : Int64, ids : Set(String)) : Array(Invoice)
      payments = in_order(among(org_id, :invoice_payments, ids, "invoice_id")).where(reversal_id: nil).all(as: PaymentRow).group_by(&.invoice_id)
      credits = in_order(among(org_id, :credit_notes, ids, "invoice_id")).all(as: CreditRow).group_by(&.invoice_id)
      in_order(among(org_id, :invoices, ids)).all(as: Invoice).map do |invoice|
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

    private def vendor_credits(org_id : Int64, ids : Set(String)) : Array(VendorCredit)
      uses = in_order(among(org_id, :vendor_credit_uses, ids, "credit_id")).where(taken_back_on: nil).all(as: CreditUseRow).group_by(&.credit_id)
      refunds = in_order(among(org_id, :vendor_credit_refunds, ids, "credit_id")).where(reversal_id: nil).all(as: CreditRefundRow).group_by(&.credit_id)
      in_order(among(org_id, :vendor_credits, ids)).all(as: VendorCredit).map do |credit|
        credit.copy_with(
          uses: (uses[credit.id]? || [] of CreditUseRow).map(&.use), refunds: (refunds[credit.id]? || [] of CreditRefundRow).map(&.refund),
        )
      end
    end

    private def deposits(org_id : Int64, ids : Set(String)) : Array(Deposit)
      uses = in_order(among(org_id, :deposit_uses, ids, "deposit_id")).where(reversal_id: nil).all(as: DepositUseRow).group_by(&.deposit_id)
      refunds = in_order(among(org_id, :deposit_refunds, ids, "deposit_id")).where(reversal_id: nil).all(as: DepositRefundRow).group_by(&.deposit_id)
      in_order(among(org_id, :deposits, ids)).all(as: Deposit).map do |deposit|
        deposit.copy_with(
          uses: (uses[deposit.id]? || [] of DepositUseRow).map(&.use), refunds: (refunds[deposit.id]? || [] of DepositRefundRow).map(&.refund),
        )
      end
    end

    private def of(org_id : Int64, table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: org_id)
    end

    # As one argument, so the statement is the same however many there are.
    private def among(org_id : Int64, table : Symbol, ids : Set(String), column : String = "id") : CQL::Query
      of(org_id, table).where("#{column} = ANY(ARRAY(SELECT jsonb_array_elements_text(CAST(? AS jsonb))))", ids.to_json)
    end

    private def in_order(query : CQL::Query) : CQL::Query
      query.order(position: :asc)
    end
  end
end
