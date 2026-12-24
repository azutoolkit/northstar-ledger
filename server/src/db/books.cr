require "./schema"
require "../ledger/values"
require "../ledger/refusal"

module Northstar
  value OrganizationRow, id : Int64, name : String, bank_balance : Cents, fixed_now : Time?
  value EntryRow, id : String, number : Int64, posting_date : Day, source_type : SourceType, source_id : String,
    description : String, actor_id : String, idempotency_key : String, reverses_id : String?, posted_at : Time do
    def with(lines : Array(JournalLine)) : JournalEntry
      JournalEntry.new(
        id: id, number: number, posting_date: posting_date, source: Source.new(type: source_type, id: source_id),
        description: description, lines: lines, actor_id: actor_id, idempotency_key: idempotency_key,
        reverses_id: reverses_id, posted_at: posted_at,
      )
    end
  end
  value ApprovalRow, proposal_id : String, person_id : String, approved_at : Time do
    def decision : Decision
      Decision.new(by: person_id, at: approved_at)
    end
  end

  # Something by its place in its list.
  value PlacedRow, position : Int64, id : String

  value PaymentRow, id : String, invoice_id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?

  # A command that was done, and what it answered.
  value Receipt, actor_id : String, command : JSON::Any, outcome : JSON::Any

  # One organization's rows, read and written inside a transaction. Nothing here decides anything: the rules are in
  # `src/ledger`.
  class Books
    getter organization : OrganizationRow

    # Opens the books for a change. The organization's row is locked first, so its commands run one after another:
    # entry numbers have no gaps, and no command decides on something another one is changing.
    def self.change(org_id : Int64, & : Books -> T) : T forall T
      # The answer may be nil or false, which the transaction's own answer could not be told from a rollback.
      answers = [] of T
      DATABASE.transaction do
        organization = DATABASE.query.from(:organizations).where(id: org_id).lock.first!(as: OrganizationRow)
        answers << yield new(organization)
      end
      raise "The change was rolled back" if answers.empty?
      answers.first
    end

    # Opens the books to look at, without holding anybody up.
    def self.view(org_id : Int64, & : Books -> T) : T forall T
      yield new(DATABASE.query.from(:organizations).where(id: org_id).first!(as: OrganizationRow))
    end

    def initialize(@organization : OrganizationRow)
    end

    def org_id : Int64
      organization.id
    end

    # In whole seconds: the interface shows no less, and PostgreSQL would round what is finer.
    def now : Time
      organization.fixed_now || Azu::Clock.now.to_utc.at_beginning_of_second
    end

    def policy : Policy
      DATABASE.query.from(:organizations).where(id: org_id).first!(as: Policy)
    end

    def periods : Array(Period)
      rows(:accounting_periods).order(start_date: :asc).all(as: Period)
    end

    # Months are opened a year ahead, so a new one never starts closed.
    def open_months_ahead : Nil
      last = periods.last?.try(&.end) || now.at_beginning_of_month - 1.day
      while last < now.shift(years: 1)
        first = last.at_beginning_of_day + 1.day
        last = first.at_end_of_month.at_beginning_of_day
        DATABASE.insert.into(:accounting_periods)
          .values(org_id: org_id, start_date: first, end_date: last, status: PeriodStatus::OPEN.to_s).commit
      end
    end

    def lock_period(period : Period) : Nil
      DATABASE.update.table(:accounting_periods).set(status: PeriodStatus::LOCKED.to_s).where(org_id: org_id, start_date: period.start).commit
    end

    def period_open?(day : Day) : Bool
      periods.any?(&.takes?(day))
    end

    def vendor(id : String) : Vendor?
      rows(:vendors).where(id: id).first(as: Vendor)
    end

    def vendors : Array(Vendor)
      ordered(:vendors).all(as: Vendor)
    end

    def add_vendor(vendor : Vendor) : Nil
      DATABASE.insert.into(:vendors).values(org_id: org_id, id: vendor.id, name: vendor.name, bank_last4: vendor.bank_last4).commit
    end

    def people : Array(Person)
      ordered(:people).all(as: Person)
    end

    def owner?(person_id : String) : Bool
      people.any? { |person| person.id == person_id && person.owner? }
    end

    def change_policy(policy : Policy) : Nil
      DATABASE.update.table(:organizations).set(
        auto_limit_cents: policy.auto_limit, min_confidence: policy.min_confidence, dual_approval_above_cents: policy.dual_approval_above,
        sales_tax_bps: policy.sales_tax_bps, auto_post: policy.auto_post, auto_match: policy.auto_match, send_reminders: policy.send_reminders,
      ).where(id: org_id).commit
    end

    def letterhead : Letterhead
      DATABASE.query.from(:organizations).where(id: org_id).first!(as: Letterhead)
    end

    def change_letterhead(letterhead : Letterhead) : Nil
      DATABASE.update.table(:organizations).set(
        color: letterhead.color, address: letterhead.address, instructions: letterhead.instructions, logo: letterhead.logo,
      ).where(id: org_id).commit
    end

    def logo : Bytes?
      DATABASE.query.from(:logos).select(:content).where(org_id: org_id).first(as: {content: Bytes}).try(&.[:content]) if letterhead.logo
    end

    def save_logo(content : Bytes) : Nil
      DATABASE.with_connection(&.exec("INSERT INTO logos (org_id, content) VALUES ($1, $2) ON CONFLICT (org_id) DO UPDATE SET content = $2", org_id, content))
    end

    def add_customer(customer : Customer) : Nil
      DATABASE.insert.into(:customers)
        .values(org_id: org_id, id: customer.id, name: customer.name, terms_days: customer.terms_days, email: customer.email, address: customer.address).commit
    end

    def save_customer(customer : Customer) : Nil
      update(:customers, customer.id).set(terms_days: customer.terms_days, email: customer.email, address: customer.address).commit
    end

    def customers : Array(Customer)
      ordered(:customers).all(as: Customer)
    end

    # The person work without a person is done as.
    def agent(id : String) : Person
      rows(:people).where(id: id, kind: "agent").first(as: Person) || raise "#{organization.name} has no agent #{id}"
    end

    def change_bank(vendor : Vendor) : Nil
      update(:vendors, vendor.id).set(bank_last4: vendor.bank_last4, bank_changes: json(vendor.bank_changes)).commit
    end

    def customer(id : String) : Customer?
      rows(:customers).where(id: id).first(as: Customer)
    end

    # --- The journal

    def entry(id : String) : JournalEntry?
      entry_where(id: id)
    end

    def entry_by_key(key : String) : JournalEntry?
      entry_where(idempotency_key: key)
    end

    def reversal_of(entry_id : String) : JournalEntry?
      entry_where(reverses_id: entry_id)
    end

    def last_entry_number : Int64
      rows(:journal_entries).select(:number).order(number: :desc).limit(1).first(as: Int64) || 0_i64
    end

    def add_entry(entry : JournalEntry) : Nil
      DATABASE.insert.into(:journal_entries).values(
        org_id: org_id, id: entry.id, number: entry.number, posting_date: entry.posting_date,
        source_type: entry.source.type.to_s, source_id: entry.source.id, description: entry.description,
        actor_id: entry.actor_id, idempotency_key: entry.idempotency_key, reverses_id: entry.reverses_id,
        posted_at: entry.posted_at, line_count: entry.lines.size, total_cents: entry.lines.sum(&.debit),
      ).commit
      lines = entry.lines.map_with_index(1) do |line, index|
        {
          :org_id => org_id, :entry_id => entry.id, :line => index, :account => line.account,
          :debit_cents => line.debit, :credit_cents => line.credit,
        } of Symbol => DB::Any
      end
      DATABASE.insert.into(:journal_lines).values(lines).commit
    end

    private def entry_where(**condition) : JournalEntry?
      return unless row = rows(:journal_entries).where(**condition).first(as: EntryRow)
      row.with(rows(:journal_lines).where(entry_id: row.id).order(line: :asc).all(as: JournalLine))
    end

    # --- Bills and proposals

    def bill(id : String) : Bill?
      rows(:bills).where(id: id).first(as: Bill)
    end

    # How far back a vendor's bills say anything about the next one.
    RECENT_BILLS = 12

    # A vendor's last bills that count, the newest first. One from the opening balances may be the rest of a larger bill,
    # so it says nothing about what is usual.
    def recent_bills(vendor_id : String) : Array(Bill)
      ids = ids_from(<<-SQL, vendor_id)
        SELECT id FROM bills WHERE org_id = $1 AND vendor_id = $2 AND NOT voided AND opening IS NULL ORDER BY bill_date DESC, id COLLATE "C" DESC LIMIT #{RECENT_BILLS}
        SQL
      ids.compact_map { |id| bill(id) }
    end

    # Another bill of this vendor with the same number.
    def duplicate_of(proposal : Proposal) : Bill?
      ids_from(<<-SQL, proposal.vendor_id, proposal.bill_number, proposal.id).first?.try { |id| bill(id) }
        SELECT id FROM bills
        WHERE org_id = $1 AND vendor_id = $2 AND lower(number) = lower($3) AND NOT voided AND proposal_id IS DISTINCT FROM $4
        SQL
    end

    # The same number written another way, or the same amount on the same day under another number. `one` and `other` are
    # tables or their names in the query.
    def self.similar(one : String, other : String, other_number : String) : String
      <<-SQL
        ((plain_number(#{one}.bill_number) <> '' AND plain_number(#{one}.bill_number) = plain_number(#{other}.#{other_number}))
          OR (#{one}.amount_cents = #{other}.amount_cents AND #{one}.bill_date = #{other}.bill_date))
        SQL
    end

    # Whether another bill of this vendor may be the same one again.
    def similar_bill?(proposal : Proposal) : Bool
      any?(<<-SQL, *on_paper(proposal))
        SELECT 1 FROM bills other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND NOT other.voided AND other.proposal_id IS DISTINCT FROM $3
          AND #{Books.similar("one", "other", "number")} LIMIT 1
        SQL
    end

    # Whether another one that waits or was rejected may be the same bill.
    def similar_proposal?(proposal : Proposal) : Bool
      any?(<<-SQL, *on_paper(proposal))
        SELECT 1 FROM proposals other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND other.id <> $3 AND other.status IN ('PENDING', 'REJECTED')
          AND #{Books.similar("one", "other", "bill_number")} LIMIT 1
        SQL
    end

    ON_PAPER = "(SELECT $4::text AS bill_number, $5::bigint AS amount_cents, $6::date AS bill_date)"

    private def on_paper(proposal : Proposal)
      {proposal.vendor_id, proposal.id, proposal.bill_number, proposal.amount, proposal.bill_date}
    end

    # Of another proposal: the same person brought it in from the same vendor around then, and it was posted.
    ALONGSIDE = <<-SQL
      other.org_id = one.org_id AND other.vendor_id = one.vendor_id AND other.added_by = one.added_by AND other.id <> one.id
        AND other.status IN ('APPROVED', 'AUTO_APPLIED')
        AND other.received_at BETWEEN one.received_at - interval '720 hours' AND one.received_at + interval '720 hours'
      SQL

    # In hours, because a day is not always 24 of them. What the bills posted alongside this one come to.
    def added_alongside(proposal : Proposal) : Cents
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, proposal.id, as: Int64))
        SELECT COALESCE(sum(other.amount_cents), 0)::bigint FROM proposals one JOIN proposals other ON #{ALONGSIDE}
        WHERE one.org_id = $1 AND one.id = $2
        SQL
    end

    # A bill of this vendor that counts and has this number.
    def bill_numbered(vendor_id : String, number : String) : Bill?
      rows(:bills).where(vendor_id: vendor_id, voided: false).where("lower(number) = lower(?)", number).first(as: Bill)
    end

    def add_bill(bill : Bill) : Nil
      DATABASE.insert.into(:bills).values(
        org_id: org_id, id: bill.id, vendor_id: bill.vendor_id, number: bill.number, bill_date: bill.bill_date,
        due_date: bill.due_date, amount_cents: bill.amount, paid_cents: bill.paid, account: bill.account,
        voided: bill.voided, entry_id: bill.entry_id, proposal_id: bill.proposal_id, revision: bill.revision, opening: bill.opening,
      ).commit
    end

    # Only what has been paid ever changes, and whether the bill still counts.
    def save_bill(bill : Bill) : Nil
      update(:bills, bill.id).set(paid_cents: bill.paid, revision: bill.revision).commit
    end

    def void_bill(bill : Bill) : Nil
      update(:bills, bill.id).set(voided: true, revision: bill.revision + 1).commit
    end

    def proposal(id : String) : Proposal?
      proposal_where(id: id)
    end

    def pending_proposals : Array(Proposal)
      ids = ordered(:proposals).select(:id).where(status: ProposalStatus::PENDING.to_s).all(as: String)
      ids.compact_map { |id| proposal(id) }
    end

    def proposal_of_bill(bill_id : String) : Proposal?
      proposal_where(bill_id: bill_id)
    end

    def add_proposal(proposal : Proposal) : Nil
      DATABASE.insert.into(:proposals).values(
        org_id: org_id, id: proposal.id, vendor_id: proposal.vendor_id, bill_number: proposal.bill_number,
        bill_date: proposal.bill_date, amount_cents: proposal.amount, account: proposal.account,
        posting_date: proposal.posting_date, due_date: proposal.due_date, summary: proposal.summary,
        rationale: proposal.rationale, received_at: proposal.received_at, document: json(proposal.document),
        bank_last4: proposal.bank_last4, purchase_order: json(proposal.purchase_order), status: proposal.status.to_s,
        bank_verified_by: proposal.bank_verified_by, rejection: json(proposal.rejection),
        decided_at: proposal.decided_at, bill_id: proposal.bill_id, revision: proposal.revision, added_by: proposal.added_by,
      ).commit
      add_approvals(proposal)
    end

    def save_proposal(proposal : Proposal) : Nil
      update(:proposals, proposal.id).set(
        amount_cents: proposal.amount, account: proposal.account, posting_date: proposal.posting_date,
        due_date: proposal.due_date, status: proposal.status.to_s, bank_verified_by: proposal.bank_verified_by,
        rejection: json(proposal.rejection), decided_at: proposal.decided_at, bill_id: proposal.bill_id,
        revision: proposal.revision,
      ).commit
      DATABASE.delete.from(:proposal_approvals).where(org_id: org_id, proposal_id: proposal.id).commit
      add_approvals(proposal)
    end

    private def add_approvals(proposal : Proposal) : Nil
      proposal.approvals.each do |approval|
        DATABASE.insert.into(:proposal_approvals)
          .values(org_id: org_id, proposal_id: proposal.id, person_id: approval.by, approved_at: approval.at).commit
      end
    end

    private def proposal_where(**condition) : Proposal?
      return unless proposal = rows(:proposals).where(**condition).first(as: Proposal)
      approvals = ordered(:proposal_approvals).where(proposal_id: proposal.id).all(as: ApprovalRow)
      proposal.copy_with(approvals: approvals.map(&.decision))
    end

    # --- Invoices

    def invoice(id : String) : Invoice?
      return unless invoice = rows(:invoices).where(id: id).first(as: Invoice)
      invoice.copy_with(
        payments: ordered(:invoice_payments).where(invoice_id: id, reversal_id: nil).all(as: InvoicePayment),
        credits: ordered(:credit_notes).where(invoice_id: id).all(as: CreditNote),
      )
    end

    # Every invoice with something left to pay, the first due first.
    def open_invoices : Array(Invoice)
      open = ordered(:invoices).where(state: InvoiceState::ISSUED.to_s).where("paid_cents + credited_cents < total_cents").all(as: Invoice)
      open.compact_map { |row| invoice(row.id) }.sort_by!(&.due_date)
    end

    def last_invoice_number : Int32?
      last = rows(:invoices).select(:number).where_not_null(:number).order(number: :desc).limit(1).first(as: Int32) || 0
      last = {last, DATABASE.query.from(:organizations).select(:invoices_before).where(id: org_id).first!(as: Int32)}.max
      last if last > 0
    end

    def add_invoice(invoice : Invoice) : Nil
      DATABASE.insert.into(:invoices).values(
        org_id: org_id, id: invoice.id, number: invoice.number, reference: invoice.reference, state: invoice.state.to_s,
        customer_id: invoice.customer_id, issue_date: invoice.issue_date, due_date: invoice.due_date,
        items: json(invoice.items), tax_bps: invoice.tax_bps, prepared_by: invoice.prepared_by, note: invoice.note,
        entry_id: invoice.entry_id, total_cents: invoice.total, paid_cents: invoice.paid,
        credited_cents: invoice.credited, revision: invoice.revision,
      ).commit
    end

    def save_invoice(invoice : Invoice) : Nil
      update(:invoices, invoice.id).set(
        number: invoice.number, state: invoice.state.to_s, customer_id: invoice.customer_id,
        issue_date: invoice.issue_date, due_date: invoice.due_date, items: json(invoice.items),
        tax_bps: invoice.tax_bps, entry_id: invoice.entry_id, total_cents: invoice.total, paid_cents: invoice.paid,
        credited_cents: invoice.credited, revision: invoice.revision,
      ).commit
    end

    def add_payment(invoice_id : String, payment : InvoicePayment) : Nil
      DATABASE.insert.into(:invoice_payments).values(
        org_id: org_id, id: payment.id, invoice_id: invoice_id, on_date: payment.on, amount_cents: payment.amount,
        entry_id: payment.entry_id, bank_line_id: payment.bank_line_id,
      ).commit
    end

    def take_back_payment(id : String, reversal : JournalEntry) : Nil
      update(:invoice_payments, id).set(reversal_id: reversal.id).commit
    end

    def add_credit_note(invoice_id : String, note : CreditNote) : Nil
      DATABASE.insert.into(:credit_notes).values(
        org_id: org_id, id: note.id, invoice_id: invoice_id, on_date: note.on, amount_cents: note.amount,
        reason: note.reason, entry_id: note.entry_id,
      ).commit
    end

    # --- The bank

    def bank_line(id : String) : BankLine?
      rows(:bank_lines).where(id: id).first(as: BankLine)
    end

    def add_bank_line(line : BankLine) : Nil
      DATABASE.insert.into(:bank_lines).values(
        org_id: org_id, id: line.id, on_date: line.on, amount_cents: line.amount, description: line.description,
        match: json(line.match), revision: line.revision,
      ).commit
    end

    def add_bank_lines(lines : Array(BankLine)) : Nil
      values = lines.map do |line|
        {
          :org_id => org_id, :id => line.id, :on_date => line.on, :amount_cents => line.amount,
          :description => line.description, :revision => line.revision,
        } of Symbol => DB::Any
      end
      DATABASE.insert.into(:bank_lines).values(values).commit unless values.empty?
    end

    def bank_lines_between(first : Day, last : Day) : Array(BankLine)
      rows(:bank_lines).where("on_date BETWEEN ? AND ?", first, last).all(as: BankLine)
    end

    # Lines nobody has touched, in the order they came. One whose match was undone is a person's to decide.
    def new_bank_lines(after : Int64, limit : Int32) : Array(PlacedRow)
      ordered(:bank_lines).select(:position, :id).where(match: nil, revision: 1).where("position > ?", after).limit(limit).all(as: PlacedRow)
    end

    def save_bank_line(line : BankLine) : Nil
      update(:bank_lines, line.id).set(match: json(line.match), revision: line.revision).commit
    end

    def add_card_batch(batch : CardBatch) : Nil
      DATABASE.insert.into(:card_batches).values(
        org_id: org_id, id: batch.id, on_date: batch.on, amount_cents: batch.amount, fee_cents: batch.fee,
        entry_id: batch.entry_id, bank_line_id: batch.bank_line_id,
      ).commit
    end

    def add_bill_payment(payment : BillPayment) : Nil
      DATABASE.insert.into(:bill_payments).values(
        org_id: org_id, id: payment.id, bill_id: payment.bill_id, on_date: payment.on, amount_cents: payment.amount,
        entry_id: payment.entry_id, bank_line_id: payment.bank_line_id,
      ).commit
    end

    # Nil for one that was taken back.
    def bill_payment(id : String) : BillPayment?
      rows(:bill_payments).where(id: id, reversal_id: nil).first(as: BillPayment)
    end

    def take_back_bill_payment(id : String, reversal : JournalEntry) : Nil
      update(:bill_payments, id).set(reversal_id: reversal.id).commit
    end

    # Payments and card sales on their way to or from the bank, by their ids.
    def clearing_items(ids : Array(String)) : Array(ClearingItem)
      clearing_items_where(id: ids)
    end

    def settled_by(line : BankLine) : Array(ClearingItem)
      clearing_items_where(bank_line_id: line.id)
    end

    private def clearing_items_where(**condition) : Array(ClearingItem)
      payments = rows(:invoice_payments).where(**condition).where(reversal_id: nil).all(as: InvoicePayment)
      batches = rows(:card_batches).where(**condition).all(as: CardBatch)
      bills = rows(:bill_payments).where(**condition).where(reversal_id: nil).all(as: BillPayment)
      payments.map { |item| ClearingItem.new(item.id, true, item.amount, 0_i64, item.bank_line_id) } +
        batches.map { |item| ClearingItem.new(item.id, true, item.amount, item.fee, item.bank_line_id) } +
        bills.map { |item| ClearingItem.new(item.id, false, item.amount, 0_i64, item.bank_line_id) }
    end

    # Money on its way that no bank line has settled.
    def waiting_items : Array(ClearingItem)
      clearing_items_where(bank_line_id: nil)
    end

    # Finds the newest line with these words, going this way, that went straight to an account.
    def self.habit(words : String, inward : String) : String
      <<-SQL
        SELECT id FROM bank_lines WHERE org_id = $1 AND match #>> '{how,kind}' = 'account'
          AND md5(plain_words(description)) = md5(#{words}) AND (amount_cents > 0) = #{inward}
        ORDER BY on_date DESC, id COLLATE "C" DESC LIMIT 1
        SQL
    end

    # Points clearing items at the bank line that settled them, or frees them again. An invoice whose payment moved
    # has changed, so its revision goes up.
    def settle(items : Array(ClearingItem), line : BankLine?) : Nil
      ids = items.map(&.id)
      return if ids.empty?
      {% for table in [:invoice_payments, :card_batches, :bill_payments] %}
        DATABASE.update.table({{ table }}).set(bank_line_id: line.try(&.id)).where(org_id: org_id, id: ids).commit
      {% end %}
      invoices = rows(:invoice_payments).select(:invoice_id).where(id: ids).all(as: String).uniq!
      invoices.each do |id|
        current = invoice(id) || raise "Invoice #{id} is missing"
        save_invoice(current.copy_with(revision: current.revision + 1))
      end
    end

    # --- Opening balances

    # The entry they were posted with, unless it was taken back.
    def opening : JournalEntry?
      ids = ids_from(<<-SQL)
        SELECT id FROM journal_entries opening WHERE org_id = $1 AND source_type = 'OPENING'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = opening.org_id AND reverses_id = opening.id)
        ORDER BY number DESC LIMIT 1
        SQL
      ids.first?.try { |id| entry(id) }
    end

    # The first day anything is dated, leaving out opening balances that were taken back.
    def first_day : Day?
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, as: Time?))
        SELECT min(day)::date FROM (
          SELECT min(on_date) AS day FROM bank_lines WHERE org_id = $1
          UNION ALL
          SELECT min(posting_date) FROM journal_entries entry WHERE org_id = $1
            AND NOT (source_type = 'OPENING' AND EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND reverses_id = entry.id))
            AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND id = entry.reverses_id AND source_type = 'OPENING')
        ) AS days
        SQL
    end

    # Makes this the first month: adds the ones that are missing from it on, and drops empty ones before it.
    def start_with(start : Day) : Nil
      there = periods.map(&.start)
      # Books that were to begin elsewhere may have left a month behind.
      month = {start, there.first? || start}.min
      last = there.last? || now.at_beginning_of_month.shift(months: 11)
      while month <= last
        following = month.shift(months: 1)
        unless there.includes?(month)
          DATABASE.insert.into(:accounting_periods)
            .values(org_id: org_id, start_date: month, end_date: following - 1.day, status: PeriodStatus::OPEN.to_s).commit
        end
        month = following
      end
      DATABASE.with_connection(&.exec(<<-SQL, org_id, start))
        DELETE FROM accounting_periods period WHERE org_id = $1 AND end_date < $2::date AND status = 'OPEN'
          AND NOT EXISTS (SELECT 1 FROM journal_entries WHERE org_id = $1 AND posting_date <= period.end_date)
        SQL
    end

    # What the bank held at the start, and the last invoice number of the old books.
    def bring_forward(bank : Cents, last_invoice : Int32) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, org_id, bank, last_invoice))
        UPDATE organizations SET bank_balance_cents = bank_balance_cents - bank_opening_cents + $2, bank_opening_cents = $2, invoices_before = $3
        WHERE id = $1
        SQL
    end

    def bills_of(entry : JournalEntry) : Array(Bill)
      ordered(:bills).where(entry_id: entry.id).all(as: Bill)
    end

    def invoices_of(entry : JournalEntry) : Array(Invoice)
      ordered(:invoices).select(:id).where(entry_id: entry.id).all(as: String).compact_map { |id| invoice(id) }
    end

    # --- Commands already done

    def receipt(key : String) : Receipt?
      rows(:commands).where(key: key).first(as: Receipt)
    end

    def add_receipt(key : String, receipt : Receipt) : Nil
      DATABASE.insert.into(:commands).values(
        org_id: org_id, key: key, actor_id: receipt.actor_id, command: receipt.command, outcome: receipt.outcome, done_at: now,
      ).commit
    end

    private def any?(sql : String, *args) : Bool
      !DATABASE.with_connection(&.query_one?(sql, org_id, *args, as: Int32)).nil?
    end

    private def ids_from(sql : String, *args) : Array(String)
      DATABASE.with_connection(&.query_all(sql, org_id, *args, as: String))
    end

    private def rows(table : Symbol) : CQL::Query
      DATABASE.query.from(table).where(org_id: org_id)
    end

    private def ordered(table : Symbol) : CQL::Query
      rows(table).order(position: :asc)
    end

    private def update(table : Symbol, id : String) : CQL::Update
      DATABASE.update.table(table).where(org_id: org_id, id: id)
    end

    private def json(value) : JSON::Any?
      JSON.parse(value.to_json) unless value.nil?
    end
  end
end
