require "../companies"

module Northstar
  # Makes a company that keeps real books. Its owner gets in through an invitation.
  class Companies::CreateService
    AGENTS = [
      {id: "agent-payables", name: "Payables agent", role: "Reads bills"},
      {id: "agent-bank", name: "Bank agent", role: "Matches the bank"},
      {id: "agent-payments", name: "Payments agent", role: "Records what customers pay online"},
    ]

    # Automatic work is off until an owner turns it on, and the limits are careful until then.
    AUTO_LIMIT          =    100_00_i64
    MIN_CONFIDENCE      =            90
    DUAL_APPROVAL_ABOVE = 10_000_00_i64

    def call(name : String, owner : String, email : String) : {Int64, String}
      DATABASE.transaction do
        org_id = DATABASE.insert.into(:organizations).values(
          name: name, auto_limit_cents: AUTO_LIMIT, min_confidence: MIN_CONFIDENCE, dual_approval_above_cents: DUAL_APPROVAL_ABOVE,
          sales_tax_bps: 0, bank_opening_cents: 0_i64, bank_balance_cents: 0_i64, invoices_before: 0, auto_post: false, auto_match: false, send_reminders: false, color: Letterheads::UpdateService::COLORS.first,
        ).last_insert_id
        Companies.add_chart(org_id)
        AGENTS.each do |agent|
          DATABASE.insert.into(:people).values(org_id: org_id, id: agent[:id], name: agent[:name], role: agent[:role], kind: "agent").commit
        end
        person_id = Companies.add_person(org_id, owner, email, AccessLevel::OWNER)
        Books.view(org_id, &.open_months_ahead)
        {org_id, person_id}
      end || raise "The company could not be created"
    end
  end
end
