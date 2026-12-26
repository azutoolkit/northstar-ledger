module Northstar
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
        balances: Records::AccountBalance.of(org_id).all(as: BalanceRow).to_h { |row| {row.account, row.balance} },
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
      true if Records::OutboxJob.of(org_id).where(kind: "match", done_at: nil).exists?
    end

    private def unfinished_documents(org_id : Int64) : Array(IncomingDocument)
      unfinished = [DocumentStatus::RECEIVED, DocumentStatus::FAILED].map(&.to_s)
      IncomingDocuments.summaries(Records::Document.of(org_id).query.order(position: :asc)).where(status: unfinished).all(as: IncomingDocument)
    end

    private def slice(org_id : Int64, selection : Selection) : Slice
      ids = selection.chosen
      Slice.new(
        journal: Assembler.journal(org_id, ids[Selection::List::Journal]),
        bills: Records::Bill.among(org_id, ids[Selection::List::Bills]).order(position: :asc).all(as: Bill),
        proposals: Assembler.proposals(org_id, ids[Selection::List::Proposals]),
        invoices: Assembler.invoices(org_id, ids[Selection::List::Invoices]),
        bank_lines: Records::BankLine.among(org_id, ids[Selection::List::BankLines]).order(position: :asc).all(as: BankLine),
        card_batches: Records::CardBatch.among(org_id, ids[Selection::List::CardBatches]).order(position: :asc).all(as: CardBatch),
        bill_payments: Records::BillPayment.among(org_id, ids[Selection::List::BillPayments]).order(position: :asc).where(reversal_id: nil).all(as: BillPayment),
        sweeps: Records::Sweep.among(org_id, ids[Selection::List::Sweeps]).order(position: :asc).all(as: Sweep),
        payouts: Records::Payout.among(org_id, ids[Selection::List::Payouts]).order(position: :asc).all(as: Payout),
        movements: Records::Movement.among(org_id, ids[Selection::List::Movements]).order(position: :asc).all(as: Movement),
        vendor_credits: Assembler.vendor_credits(org_id, ids[Selection::List::VendorCredits]),
        deposits: Assembler.deposits(org_id, ids[Selection::List::Deposits]),
        deposit_requests: Records::DepositRequest.among(org_id, ids[Selection::List::DepositRequests]).order(position: :asc).all(as: DepositRequest),
      )
    end
  end
end
