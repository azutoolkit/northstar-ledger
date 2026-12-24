require "./value"
require "./money"
require "./accounts"

# What the books hold. The JSON of each is what the interface reads (`src/ledger/*.ts` there has the same shapes).
module Northstar
  enum SourceType
    OPENING
    INVOICE
    CUSTOMER_PAYMENT
    SETTLEMENT
    CREDIT_NOTE
    WRITE_OFF
    CARD_SALES
    BANK
    BILL
    BILL_PAYMENT
    REVERSAL
  end

  enum PeriodStatus
    OPEN
    LOCKED
  end

  enum ProposalStatus
    PENDING
    APPROVED
    REJECTED
    AUTO_APPLIED
  end

  enum DocumentStatus
    RECEIVED
    PROPOSED
    FAILED
    DISMISSED
  end

  # An owner also decides on people, limits and closing. A viewer changes nothing.
  enum AccessLevel
    OWNER
    BOOKKEEPER
    VIEWER
  end

  enum LinkKind
    INVITATION
    RESET
  end

  enum InvoiceState
    DRAFT
    ISSUED
    VOID
    WRITTEN_OFF
  end

  # --- The journal

  value JournalLine, account : String, debit : Cents, credit : Cents do
    def self.debit(account : String, amount : Cents) : self
      new(account: account, debit: amount, credit: 0_i64)
    end

    def self.credit(account : String, amount : Cents) : self
      new(account: account, debit: 0_i64, credit: amount)
    end

    def one_sided? : Bool
      debit >= 0 && credit >= 0 && (debit == 0) != (credit == 0)
    end

    def reversed : self
      copy_with(debit: credit, credit: debit)
    end
  end

  value Source, type : SourceType, id : String

  # A posted entry. It never changes: a correction is another entry.
  value JournalEntry, id : String, number : Int64, posting_date : Day, source : Source, description : String,
    lines : Array(JournalLine), actor_id : String, idempotency_key : String, reverses_id : String?, posted_at : Time

  # An entry on its way into the journal.
  record EntryDraft, posting_date : Day, source : Source, description : String, lines : Array(JournalLine),
    idempotency_key : String, reverses_id : String? = nil do
    def total : Cents
      lines.sum(&.debit)
    end

    # Whether a repeat asks for what is there. Who asks makes no difference.
    def same_as?(entry : JournalEntry) : Bool
      {posting_date, source, description, lines, reverses_id} == {entry.posting_date, entry.source, entry.description, entry.lines, entry.reverses_id}
    end

    def balanced? : Bool
      lines.size >= 2 && lines.all?(&.one_sided?) && total == lines.sum(&.credit)
    end
  end

  # --- The organization

  # Whoever left stays here, because their name is on what they did.
  # `role` is what they are called, `access` is what they may do. Agents have none: they never decide.
  value Person, id : String, name : String, role : String, kind : String, access : AccessLevel?, email : String?, left_at : Time? do
    def owner? : Bool
      left_at.nil? && (access.try(&.owner?) || false)
    end

    def approver? : Bool
      left_at.nil? && (access.try { |level| level.owner? || level.bookkeeper? } || false)
    end
  end

  # A vendor's bank account was another one before this bill.
  # `undone`: a vendor's first account, taken back since.
  value BankChange, from : String, proposal_id : String, undone : Bool? = nil
  # `bank_changes` are those that were undone and matter still, then those that stand, the newest last.
  value Vendor, id : String, name : String, bank_last4 : String, bank_changes : Array(BankChange) = [] of Northstar::BankChange
  value Customer, id : String, name : String, terms_days : Int32, email : String?, address : String? = nil

  # What a company's invoices look like, and how to pay them. `logo` is where the picture is.
  value Letterhead, color : String, address : String?, instructions : String?, logo : String?

  # The limits, and what may happen without a person.
  value Policy, auto_limit : Cents, min_confidence : Int32, dual_approval_above : Cents, sales_tax_bps : Int32,
    auto_post : Bool, auto_match : Bool, send_reminders : Bool

  struct Period
    include JSON::Serializable
    include DB::Serializable
    include DB::Serializable::NonStrict

    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    @[DB::Field(key: "start_date")]
    getter start : Day
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    @[DB::Field(key: "end_date")]
    getter end : Day
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::PeriodStatus))]
    @[DB::Field(converter: Northstar::EnumColumn(Northstar::PeriodStatus))]
    getter status : PeriodStatus

    def initialize(*, @start, @end, @status)
    end

    # "December 2026"
    def name : String
      start.to_s("%B %Y")
    end

    # Whether entries may be posted on this day.
    def takes?(day : Day) : Bool
      status.open? && start <= day <= self.end
    end
  end

  # --- Bills

  value Bill, id : String, vendor_id : String, number : String, bill_date : Day, due_date : Day, amount : Cents,
    paid : Cents, account : String, voided : Bool, entry_id : String, proposal_id : String?, revision : Int32,
    opening : Bool? = nil do
    # `opening` when it came with the opening balances: its amount is what was left of it then.
    def due : Cents
      voided ? 0_i64 : amount - paid
    end
  end

  value Decision, by : String, at : Time
  value Rejection, by : String, at : Time, reason : String
  value DocumentLine, description : String, amount : Cents
  # `file_id` when the original can be opened.
  value Document, name : String, lines : Array(DocumentLine), file_id : String? = nil
  value PurchaseOrder, number : String, amount : Cents

  # The parts of a proposal a reviewer may correct.
  value ProposalTerms, amount : Cents, account : String, posting_date : Day, due_date : Day

  value Proposal, id : String, vendor_id : String, bill_number : String, bill_date : Day, amount : Cents,
    account : String, posting_date : Day, due_date : Day, summary : String, rationale : String, received_at : Time,
    document : Document, bank_last4 : String, purchase_order : PurchaseOrder?, status : ProposalStatus,
    approvals : Array(Decision) = [] of Northstar::Decision, bank_verified_by : String?, rejection : Rejection?,
    decided_at : Time?, bill_id : String?, revision : Int32, added_by : String? = nil do
    # `bank_last4` is empty when the bill names no account, `added_by` is who brought it in.
    def terms : ProposalTerms
      ProposalTerms.new(amount: amount, account: account, posting_date: posting_date, due_date: due_date)
    end
  end

  # What a bill says, in the ledger's own terms. It is a claim by whoever sent the bill: nothing here is trusted
  # before the assessment has compared it with the books. `account` is the reader's guess.
  value BillFacts, vendor : String, number : String, bill_date : Day, due_date : Day?, amount : Cents,
    lines : Array(DocumentLine), bank_last4 : String?, purchase_order : String?, account : String?, summary : String

  # A bill as it came in, on its way to becoming a proposal.
  value IncomingDocument, id : String, name : String, status : DocumentStatus, problem : String?, proposal_id : String?,
    added_by : String, added_at : Time

  # --- Invoices

  value InvoiceItem, description : String, quantity : Int32, unit_price : Cents do
    def total : Cents
      unit_price * quantity
    end
  end

  # What a draft may still change. After finalizing, nothing here moves again.
  value InvoiceTerms, customer_id : String, issue_date : Day, due_date : Day, items : Array(InvoiceItem), tax_bps : Int32

  # Until a payment has a bank line, the money waits in AR Clearing.
  value InvoicePayment, id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?
  value CreditNote, id : String, on : Day, amount : Cents, reason : String, entry_id : String

  value Invoice, id : String, number : Int32?, state : InvoiceState, customer_id : String, issue_date : Day,
    due_date : Day, items : Array(InvoiceItem), tax_bps : Int32, prepared_by : String, note : String?,
    payments : Array(InvoicePayment) = [] of Northstar::InvoicePayment, credits : Array(CreditNote) = [] of Northstar::CreditNote,
    entry_id : String?, revision : Int32, reference : String? = nil do
    # What it is called. One that came with the opening balances keeps the number it had, as `reference`.
    def called : String
      reference || number.to_s
    end

    def subtotal : Cents
      items.sum(&.total)
    end

    def tax : Cents
      Money.share(subtotal, tax_bps, 10_000)
    end

    def total : Cents
      subtotal + tax
    end

    def paid : Cents
      payments.sum(0_i64, &.amount)
    end

    def credited : Cents
      credits.sum(0_i64, &.amount)
    end

    def due : Cents
      state.issued? ? total - paid - credited : 0_i64
    end

    def overdue?(today : Day) : Bool
      due > 0 && due_date < today
    end
  end

  # --- Opening balances: what a company brings along from the books it kept before

  value OpeningInvoice, customer : String, email : String?, number : String, issue_date : Day, due_date : Day, due : Cents
  value OpeningBill, vendor : String, number : String, bill_date : Day, due_date : Day, due : Cents
  # On the account's normal side. Below zero is on the other one.
  value OpeningBalance, account : String, amount : Cents

  # Everything as it was at the start of the first day.
  value OpeningBalances, start : Day, bank : Cents, invoices : Array(OpeningInvoice), bills : Array(OpeningBill),
    balances : Array(OpeningBalance), next_invoice : Int32?

  # What the form starts from. `kept` is the reason they can no longer be taken back.
  value OpeningState, entry : JournalEntry?, kept : String?, months : Array(String), next_invoice : Int32

  # A row of a list from the old books, as far as it could be read. A person fills in the rest.
  value ListedDocument, party : String, email : String?, number : String, issued : String?, due_date : String?, due : Cents?

  # --- The bank

  # A week of card sales. The processor says up front what it will keep.
  value CardBatch, id : String, on : Day, amount : Cents, fee : Cents, entry_id : String, bank_line_id : String?

  # A vendor payment that has been sent.
  value BillPayment, id : String, bill_id : String, on : Day, amount : Cents, entry_id : String, bank_line_id : String?

  value BillAllocation, bill_id : String, amount : Cents
  value Allocation, invoice_id : String, amount : Cents

  # What a bank line turned out to be.
  abstract struct BankMatch
    include JSON::Serializable
    extend JsonText

    use_json_discriminator "kind", {clearing: ClearingMatch, invoices: InvoicesMatch, bills: BillsMatch, account: AccountMatch}
  end

  # Money already in the books that was on its way.
  struct ClearingMatch < BankMatch
    getter kind : String = "clearing"
    @[JSON::Field(key: "itemIds")]
    getter item_ids : Array(String)
    @[JSON::Field(key: "acceptFee")]
    getter? accept_fee : Bool

    def initialize(@item_ids, @accept_fee)
    end
  end

  # Customers paid, and nobody has recorded it yet.
  struct InvoicesMatch < BankMatch
    getter kind : String = "invoices"
    getter allocations : Array(Allocation)

    def initialize(@allocations)
    end
  end

  # Vendors were paid, and nobody has recorded it yet.
  struct BillsMatch < BankMatch
    getter kind : String = "bills"
    getter allocations : Array(BillAllocation)

    def initialize(@allocations)
    end
  end

  # Something with no document, such as a bank fee.
  struct AccountMatch < BankMatch
    getter kind : String = "account"
    getter account : String
  end

  # Of an invoice or of a bill.
  value CreatedPayment, invoice_id : String? = nil, bill_id : String? = nil, payment_id : String

  # `created_payments` are the ones the match recorded itself, so undoing it takes them back too.
  value MatchMade, how : BankMatch, by : String, at : Time, entry_ids : Array(String), created_payments : Array(CreatedPayment)

  # What an import did: lines that are new, and lines that were here already.
  value StatementImported, kind : String = "statement", added : Int32, known : Int32

  # Above zero came in, below zero went out.
  value BankLine, id : String, on : Day, amount : Cents, description : String, match : MatchMade?, revision : Int32 do
    def inward? : Bool
      amount > 0
    end

    def size : Cents
      amount.abs
    end
  end

  # Money that has left one side and not yet shown up at the bank.
  record ClearingItem, id : String, inward : Bool, amount : Cents, fee : Cents, bank_line_id : String? do
    def net : Cents
      amount - fee
    end
  end

  # --- The books, as the interface loads them

  # The lists that never stop growing, or a part of them.
  value Slice, journal : Array(JournalEntry), bills : Array(Bill), proposals : Array(Proposal), invoices : Array(Invoice),
    bank_lines : Array(BankLine), card_batches : Array(CardBatch), bill_payments : Array(BillPayment)

  # `next` is the place of the last row, when there are more.
  value HistoryPage, rows : Slice, next : String?

  # What went through each revenue and expense account in one month: debits less credits.
  value MonthActivity, start : Day, net : Hash(String, Cents)

  # What went through every account from one day to another: debits less credits. `brought` was there before.
  # `earlier` is the revenue and spending of the years before the one `to` is in.
  value SpanTotals, from : Day, to : Day, brought : Hash(String, Cents), moved : Hash(String, Cents), earlier : Cents

  # The totals are of everything. The lists that never stop growing hold only what matters now.
  value Snapshot, company : String, people : Array(Person), vendors : Array(Vendor), periods : Array(Period),
    policy : Policy, letterhead : Letterhead, journal : Array(JournalEntry), balances : Hash(String, Cents), last_entry : Int64,
    bills : Array(Bill), proposals : Array(Proposal), customers : Array(Customer), invoices : Array(Invoice), last_invoice : Int32, bank_balance : Cents, bank_lines : Array(BankLine),
    card_batches : Array(CardBatch), bill_payments : Array(BillPayment), documents : Array(IncomingDocument),
    matching : Bool? = nil
end
