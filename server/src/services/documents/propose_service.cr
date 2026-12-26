module Northstar
  # Turns what a bill or a credit says into a proposal somebody can decide on.
  class Documents::ProposeService
    AGENT       = "agent-payables"
    USUAL_TERMS = 30.days
    # Where a new vendor's bill starts when the reader has no idea. A person looks at it either way.
    FALLBACK = "5050"

    def initialize(@books : Books, @now : Time)
      @documents = IncomingDocuments.new(@books)
    end

    # The same document always becomes the same proposal.
    def call(document : IncomingDocument, facts : BillFacts) : Proposal
      id = "p-#{document.id.lchop("doc-")}"
      if existing = @books.proposal(id)
        return existing
      end
      vendor = facts.vendor_id.try { |known| @books.vendor(known) } || @books.vendor_named(facts.vendor) || add_vendor(facts.vendor)
      # Whoever typed it said what it is for.
      account, split = (over_lines(facts) if facts.typed) || charged(vendor, facts)
      proposal = proposal(id, document, facts, vendor).copy_with(account: account, split: split)
      @books.add_proposal(proposal)
      @documents.became(document.id, proposal)
      proposal
    end

    private def proposal(id : String, document : IncomingDocument, facts : BillFacts, vendor : Vendor) : Proposal
      Proposal.new(
        id: id, vendor_id: vendor.id, bill_number: facts.number, bill_date: facts.bill_date, amount: facts.amount,
        account: FALLBACK, posting_date: posting_date(facts), due_date: due_date(facts, vendor),
        summary: facts.summary, rationale: rationale(document, facts), received_at: document.added_at,
        document: Document.new(name: document.name, lines: facts.lines, file_id: facts.typed ? nil : document.id),
        # A credit asks for no money, so it says nothing about where to send any.
        bank_last4: facts.credit? ? "" : facts.bank_last4 || "",
        # Only an order the books know would be evidence, and they keep none yet.
        purchase_order: nil, status: ProposalStatus::PENDING, bank_verified_by: nil, rejection: nil, decided_at: nil,
        bill_id: nil, revision: 1, added_by: document.added_by, kind: facts.kind, typed: facts.typed ? true : nil,
      )
    end

    private def rationale(document : IncomingDocument, facts : BillFacts) : String
      return "Typed in by hand, without a document." if facts.typed
      order = facts.purchase_order
      order ? "Read from #{document.name}. It names order #{order}." : "Read from #{document.name}."
    end

    # Whoever approves the first bill of a new vendor sees when another has nearly the same name. Its bank details are left empty: the ones on its first bill have to be confirmed like any changed ones.
    private def add_vendor(name : String) : Vendor
      vendor = Vendor.new(id: "v-#{Random::Secure.hex(8)}", name: name, bank_last4: "")
      @books.add_vendor(vendor)
      vendor
    end

    # A vendor's usual account, unless there is none yet or the last bill had several. A person looks at every split.
    private def charged(vendor : Vendor, facts : BillFacts) : {String, Array(Part)?}
      last = @books.recent_bills(vendor.id).first?
      usual = known(last.try(&.account))
      return {usual, nil} if usual && last.try(&.split).nil?
      over_lines(facts) || {usual || guess_of(facts) || FALLBACK, nil}
    end

    # What each line was for, when that is known of all of them and comes to the bill.
    private def over_lines(facts : BillFacts) : {String, Array(Part)?}?
      return unless facts.lines.sum(&.amount) == facts.amount
      parts = facts.lines.compact_map { |line| known(line.account).try { |account| Part.new(account: account, amount: line.amount) } }
      return unless parts.size == facts.lines.size
      account, split = Charge.over(parts)
      {account, split} if split.nil? || (split.size <= Charge::MOST_PARTS && split.all?(&.amount.> 0))
    end

    private def guess_of(facts : BillFacts) : String?
      known(facts.account)
    end

    private def known(account : String?) : String?
      account.try { |code| code if @books.chart.billable?(code) }
    end

    # The bill's own date, unless its month is closed or it has not come yet.
    private def posting_date(facts : BillFacts) : Day
      today = Dates.of(@now)
      facts.bill_date <= today && @books.period_open?(facts.bill_date) ? facts.bill_date : today
    end

    private def due_date(facts : BillFacts, vendor : Vendor) : Day
      return facts.bill_date if facts.credit?
      due = facts.due_date
      due && due >= facts.bill_date ? due : facts.bill_date + (vendor.terms_days.try(&.days) || USUAL_TERMS)
    end
  end
end
