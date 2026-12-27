module Northstar
  # What the company set for itself.
  class Books
    def policy : Policy
      Records::Organization.of(org_id).first!(as: Policy)
    end

    def change_policy(policy : Policy) : Nil
      Records::Organization.change(org_id).set(
        auto_limit_cents: policy.auto_limit, min_confidence: policy.min_confidence, dual_approval_above_cents: policy.dual_approval_above,
        sales_tax_bps: policy.sales_tax_bps, auto_post: policy.auto_post, auto_match: policy.auto_match, send_reminders: policy.send_reminders,
      ).commit
    end

    def letterhead : Letterhead
      Records::Organization.of(org_id).first!(as: Letterhead)
    end

    def change_letterhead(letterhead : Letterhead) : Nil
      Records::Organization.change(org_id).set(
        color: letterhead.color, address: letterhead.address, instructions: letterhead.instructions, logo: letterhead.logo,
      ).commit
    end

    def logo : Bytes?
      Records::Logo.of(org_id).query.select(:content).first(as: {content: Bytes}).try(&.[:content]) if letterhead.logo
    end

    def save_logo(content : Bytes) : Nil
      Records::Logo.put(org_id, [{content: content}], by: [] of Symbol, update: [:content])
    end
  end
end
