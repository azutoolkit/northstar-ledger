require "./names"

module Northstar
  # What may happen to a proposed bill. `src/ledger/policy.ts` in the interface has the same rules and explains them on
  # screen; here they decide what is posted without a person.
  struct Assessment
    enum Tier
      # Posts by itself.
      Automatic = 1
      # A person decides.
      Review = 2
      # Stopped until something is resolved.
      Stopped = 3
    end

    enum Stop
      Duplicate
      DuplicateCredit
      Bank
      Period
    end

    # What keeps a bill from posting by itself, though a person may approve it.
    enum Doubt
      NoAccount
      SimilarBill
      SimilarCredit
      SimilarProposal
      SimilarVendor
      Split
      RetiredAccount
      Typed
    end

    # Why one person is not enough: the amount, a changed bank account, or many bills added by the one who approves:
    # of one vendor, or spread over vendors nobody else knows.
    enum SecondPerson
      Amount
      Bank
      Own
      Spread
    end

    # What each fact the ledger can check itself is worth. They add up to 100.
    WEIGHTS = {"history" => 25, "amount" => 25, "account" => 20, "expected" => 15, "document" => 15}

    getter stops : Array(Stop)
    getter passed : Array(String)
    getter doubts : Array(Doubt)
    getter second_person : SecondPerson?

    def initialize(@stops, @doubts, @passed, @second_person, @within_limits : Bool)
    end

    def approvals_required : Int32
      second_person ? 2 : 1
    end

    def confidence : Int32
      Assessment.confidence(passed)
    end

    def tier : Tier
      return Tier::Stopped unless stops.empty?
      @within_limits && doubts.empty? && second_person.nil? ? Tier::Automatic : Tier::Review
    end

    def self.confidence(passed : Array(String)) : Int32
      passed.sum { |signal| WEIGHTS[signal] }
    end
  end

  # Weighs a proposal against the books. What the agent says about its own confidence is not an input: an agent must not
  # be able to talk its way past the limit.
  class Assessor
    FAMILIAR_BILLS =    3
    USUAL_RANGE    = 0.15
    # What a credit comes to, and when, has nothing to do with the bills before it.
    OF_BILLS_ONLY = %w[amount expected]

    def initialize(@books : Books)
    end

    def assess(proposal : Proposal) : Assessment
      policy = @books.policy
      earlier = @books.recent_bills(proposal.vendor_id).reject { |bill| bill.proposal_id == proposal.id }
      passed = evidence(proposal, earlier)
      Assessment.new(
        stops: stops(proposal), doubts: doubts(proposal, earlier: earlier), passed: passed, second_person: second_person(proposal),
        within_limits: !proposal.credit? && Assessment.confidence(passed) >= policy.min_confidence && proposal.amount <= policy.auto_limit,
      )
    end

    # Why this bill needs two people, if it does. Somebody who brings in many bills of one vendor, or of vendors only they
    # know, cannot approve them alone once they pass the limit together. Where only one person may approve, that person is enough for all but the amount.
    def second_person(proposal : Proposal) : Assessment::SecondPerson?
      limit = @books.policy.dual_approval_above
      return Assessment::SecondPerson::Amount if proposal.amount > limit
      return if @books.people.count(&.approver?) < 2
      if own?(proposal)
        alongside = @books.added_alongside(proposal)
        return Assessment::SecondPerson::Own if proposal.amount + alongside.same > limit
        return Assessment::SecondPerson::Spread if proposal.amount + alongside.same + alongside.spread > limit
      end
      Assessment::SecondPerson::Bank if bank_change(proposal).try { |change| change.from.presence || known_before?(proposal) }
    end

    # Whether another bill's account was confirmed for this vendor and taken back. Undoing it must not make the next account
    # look like a first one, which a single person may confirm.
    private def known_before?(proposal : Proposal) : Bool
      vendor = @books.vendor(proposal.vendor_id)
      vendor ? vendor.bank_changes.any? { |change| change.undone && change.proposal_id != proposal.id } : false
    end

    # Nobody but whoever brought it in has approved it.
    private def own?(proposal : Proposal) : Bool
      proposal.added_by.try { |person| proposal.approvals.all? { |approval| approval.by == person } } || false
    end

    # The change of bank details this bill asks for, or made. A bill that names no account changes nothing.
    def bank_change(proposal : Proposal) : BankChange?
      return unless vendor = @books.vendor(proposal.vendor_id)
      made = vendor.bank_changes.find { |change| change.proposal_id == proposal.id && !change.undone }
      return made if made
      return if !proposal.status.pending? || proposal.bank_last4.empty? || proposal.bank_last4 == vendor.bank_last4
      BankChange.new(from: vendor.bank_last4, proposal_id: proposal.id)
    end

    def stops(proposal : Proposal) : Array(Assessment::Stop)
      stops = [] of Assessment::Stop
      stops << Assessment::Stop::Duplicate if duplicate_of(proposal)
      stops << Assessment::Stop::DuplicateCredit if duplicate_credit_of(proposal)
      stops << Assessment::Stop::Bank if bank_changed?(proposal)
      stops << Assessment::Stop::Period unless @books.period_open?(proposal.posting_date)
      stops
    end

    def duplicate_of(proposal : Proposal) : Bill?
      @books.duplicate_of(proposal) unless proposal.credit?
    end

    def duplicate_credit_of(proposal : Proposal) : VendorCredit?
      return unless proposal.credit?
      known = @books.credit_numbered(proposal.vendor_id, proposal.bill_number)
      known unless known.try(&.proposal_id) == proposal.id
    end

    private def bank_changed?(proposal : Proposal) : Bool
      proposal.bank_verified_by.nil? && !bank_change(proposal).nil?
    end

    private def doubts(proposal : Proposal, earlier : Array(Bill)) : Array(Assessment::Doubt)
      doubts = proposal.credit? ? doubts_about_credit(proposal) : doubts_about_bill(proposal)
      doubts << Assessment::Doubt::SimilarProposal if @books.similar_proposal?(proposal)
      doubts << Assessment::Doubt::SimilarVendor if earlier.empty? && lookalike?(proposal.vendor_id)
      doubts << Assessment::Doubt::Split if proposal.split
      # Where the next one goes is a guess, however usual the bill is.
      doubts << Assessment::Doubt::RetiredAccount if earlier.first?.try { |last| @books.chart.find?(last.account).try(&.retired) }
      doubts << Assessment::Doubt::Typed if proposal.typed
      doubts
    end

    private def doubts_about_bill(proposal : Proposal) : Array(Assessment::Doubt)
      doubts = [] of Assessment::Doubt
      doubts << Assessment::Doubt::NoAccount if proposal.bank_last4.empty? && !proposal.typed
      doubts << Assessment::Doubt::SimilarBill if duplicate_of(proposal).nil? && @books.similar_bill?(proposal)
      doubts
    end

    # It asks for no money, so it needs no account to send any to.
    private def doubts_about_credit(proposal : Proposal) : Array(Assessment::Doubt)
      similar = duplicate_credit_of(proposal).nil? && @books.similar_credit?(proposal)
      similar ? [Assessment::Doubt::SimilarCredit] : [] of Assessment::Doubt
    end

    # "Acme LLC", where "Acme Inc" is known.
    private def lookalike?(vendor_id : String) : Bool
      return false unless vendor = @books.vendor(vendor_id)
      name = Names::Company.of(vendor.name)
      @books.vendors.any? { |other| other.id != vendor.id && Names::Company.of(other.name).differs_in_form?(name) }
    end

    private def evidence(proposal : Proposal, earlier : Array(Bill)) : Array(String)
      familiar = earlier.size >= FAMILIAR_BILLS
      usual = usual_amount?(proposal.amount, earlier)
      order = proposal.purchase_order
      {
        "history"  => familiar,
        "amount"   => usual,
        "account"  => proposal.split.nil? && earlier.first?.try { |bill| bill.split.nil? && bill.account == proposal.account } || false,
        "expected" => order ? order.amount == proposal.amount : familiar && usual,
        "document" => !proposal.typed && proposal.document.lines.sum(&.amount) == proposal.amount,
      }.select { |signal, passed| passed && !(proposal.credit? && signal.in?(OF_BILLS_ONLY)) }.keys
    end

    private def usual_amount?(amount : Cents, earlier : Array(Bill)) : Bool
      usual = median(earlier.map(&.amount))
      usual > 0 && (amount - usual).abs <= usual * USUAL_RANGE
    end

    private def median(amounts : Array(Cents)) : Float64
      return 0.0 if amounts.empty?
      sorted = amounts.sort
      middle = sorted.size // 2
      sorted.size.odd? ? sorted[middle].to_f : (sorted[middle - 1] + sorted[middle]) / 2
    end
  end
end
