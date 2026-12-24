require "./approvals"
require "./matching"

module Northstar
  # Turns what a bill says into a proposal somebody can decide on.
  class Intake
    AGENT       = "agent-payables"
    USUAL_TERMS = 30.days
    # Where a new vendor's bill starts when the reader has no idea. A person looks at it either way.
    FALLBACK     = "5050"
    COMPANY_FORM = /\b(inc|incorporated|llc|ltd|limited|corp|corporation|co|company)\b/

    def initialize(@books : Books, @now : Time)
      @documents = IncomingDocuments.new(@books)
    end

    # The same document always becomes the same proposal.
    def propose(document : IncomingDocument, facts : BillFacts) : Proposal
      id = "p-#{document.id.lchop("doc-")}"
      if existing = @books.proposal(id)
        return existing
      end
      vendor = vendor_named(facts.vendor) || add_vendor(facts.vendor)
      proposal = proposal(id, document, facts, vendor)
      @books.add_proposal(proposal)
      @documents.became(document.id, proposal)
      proposal
    end

    private def proposal(id : String, document : IncomingDocument, facts : BillFacts, vendor : Vendor) : Proposal
      Proposal.new(
        id: id, vendor_id: vendor.id, bill_number: facts.number, bill_date: facts.bill_date, amount: facts.amount,
        account: account_for(vendor, facts), posting_date: posting_date(facts), due_date: due_date(facts),
        summary: facts.summary, rationale: rationale(document, facts), received_at: document.added_at,
        document: Document.new(name: document.name, lines: facts.lines, file_id: document.id),
        # A bill that names no bank account is paid to the one already known.
        bank_last4: facts.bank_last4 || vendor.bank_last4,
        # Only an order the books know would be evidence, and they keep none yet.
        purchase_order: nil, status: ProposalStatus::PENDING, bank_verified_by: nil, rejection: nil, decided_at: nil,
        bill_id: nil, revision: 1,
      )
    end

    private def rationale(document : IncomingDocument, facts : BillFacts) : String
      order = facts.purchase_order
      order ? "Read from #{document.name}. It names order #{order}." : "Read from #{document.name}."
    end

    # "Meridian Supply" and "MERIDIAN SUPPLY, INC." are one vendor.
    private def vendor_named(name : String) : Vendor?
      wanted = plain_name(name)
      @books.vendors.find { |vendor| plain_name(vendor.name) == wanted }
    end

    private def plain_name(name : String) : String
      plain = Matching.plain(name)
      plain.gsub(COMPANY_FORM, "").squeeze(' ').strip.presence || plain
    end

    # Its bank details are left empty: the ones on its first bill have to be confirmed like any changed ones.
    private def add_vendor(name : String) : Vendor
      vendor = Vendor.new(id: "v-#{Random::Secure.hex(8)}", name: name, bank_last4: "")
      @books.add_vendor(vendor)
      vendor
    end

    private def account_for(vendor : Vendor, facts : BillFacts) : String
      @books.recent_bills(vendor.id).first?.try(&.account) || guess_of(facts) || FALLBACK
    end

    private def guess_of(facts : BillFacts) : String?
      facts.account.try { |code| code if Chart::BY_CODE.has_key?(code) && Chart.billable?(code) }
    end

    # The bill's own date, unless its month is closed or it has not come yet.
    private def posting_date(facts : BillFacts) : Day
      today = Dates.of(@now)
      facts.bill_date <= today && @books.period_open?(facts.bill_date) ? facts.bill_date : today
    end

    private def due_date(facts : BillFacts) : Day
      due = facts.due_date
      due && due >= facts.bill_date ? due : facts.bill_date + USUAL_TERMS
    end
  end
end
