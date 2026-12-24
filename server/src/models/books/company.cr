module Northstar
  # What the company set for itself.
  class Books
    def policy : Policy
      DATABASE.query.from(:organizations).where(id: org_id).first!(as: Policy)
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
  end
end
