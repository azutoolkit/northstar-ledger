module Northstar
  # Changes the limits, the sales tax and what may happen without a person.
  class Policies::UpdateService
    include CommandService

    def call(changes : PolicyChanges) : Policies::UpdateResponse
      Northstar.refuse("not_allowed", "Only an owner can change this.") unless @books.owner?(@actor_id)
      Northstar.refuse("invalid_input", "This is more or less than it can be.") unless possible?(changes)
      policy = changed(@books.policy, changes)
      @books.change_policy(policy)
      Policies::UpdateResponse.new(policy: policy)
    end

    private def possible?(changes : PolicyChanges) : Bool
      {changes.auto_limit, changes.dual_approval_above}.all? { |cents| cents.nil? || 0 <= cents <= Money::MOST } &&
        (50..100).includes?(changes.min_confidence || 50) && (0..10_000).includes?(changes.sales_tax_bps || 0)
    end

    private def changed(policy : Policy, changes : PolicyChanges) : Policy
      Policy.new(
        auto_limit: or(changes.auto_limit, policy.auto_limit),
        min_confidence: or(changes.min_confidence, policy.min_confidence),
        dual_approval_above: or(changes.dual_approval_above, policy.dual_approval_above),
        sales_tax_bps: or(changes.sales_tax_bps, policy.sales_tax_bps),
        auto_post: or(changes.auto_post, policy.auto_post),
        auto_match: or(changes.auto_match, policy.auto_match),
        send_reminders: or(changes.send_reminders, policy.send_reminders),
      )
    end

    # `||` would take a switch that is turned off for one that is not named.
    private def or(change : T?, now : T) : T forall T
      change.nil? ? now : change
    end
  end
end
