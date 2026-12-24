require "../db/books"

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
      Bank
      Period
    end

    # What each fact the ledger can check itself is worth. They add up to 100.
    WEIGHTS = {"history" => 25, "amount" => 25, "account" => 20, "expected" => 15, "document" => 15}

    getter stops : Array(Stop)
    getter passed : Array(String)
    getter approvals_required : Int32

    def initialize(@stops, @passed, @approvals_required, @within_limits : Bool)
    end

    def confidence : Int32
      Assessment.confidence(passed)
    end

    def tier : Tier
      return Tier::Stopped unless stops.empty?
      @within_limits ? Tier::Automatic : Tier::Review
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

    def initialize(@books : Books)
    end

    def assess(proposal : Proposal) : Assessment
      policy = @books.policy
      passed = evidence(proposal)
      Assessment.new(
        stops: stops(proposal), passed: passed, approvals_required: proposal.amount > policy.dual_approval_above ? 2 : 1,
        within_limits: Assessment.confidence(passed) >= policy.min_confidence && proposal.amount <= {policy.auto_limit, policy.dual_approval_above}.min,
      )
    end

    def stops(proposal : Proposal) : Array(Assessment::Stop)
      stops = [] of Assessment::Stop
      stops << Assessment::Stop::Duplicate if duplicate_of(proposal)
      stops << Assessment::Stop::Bank if bank_changed?(proposal)
      stops << Assessment::Stop::Period unless @books.period_open?(proposal.posting_date)
      stops
    end

    def duplicate_of(proposal : Proposal) : Bill?
      @books.duplicate_of(proposal)
    end

    private def bank_changed?(proposal : Proposal) : Bool
      return false if proposal.bank_verified_by
      vendor = @books.vendor(proposal.vendor_id)
      !vendor.nil? && vendor.bank_last4 != proposal.bank_last4
    end

    private def evidence(proposal : Proposal) : Array(String)
      earlier = @books.recent_bills(proposal.vendor_id).reject { |bill| bill.proposal_id == proposal.id }
      familiar = earlier.size >= FAMILIAR_BILLS
      usual = usual_amount?(proposal.amount, earlier)
      order = proposal.purchase_order
      {
        "history"  => familiar,
        "amount"   => usual,
        "account"  => earlier.first?.try(&.account) == proposal.account,
        "expected" => order ? order.amount == proposal.amount : familiar && usual,
        "document" => proposal.document.lines.sum(&.amount) == proposal.amount,
      }.select { |_, passed| passed }.keys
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
