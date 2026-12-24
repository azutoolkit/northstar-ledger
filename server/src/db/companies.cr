require "./books"
require "../ledger/company"
require "../ledger/letterhead"
require "../ledger/names"
require "./schema"

module Northstar
  # Makes a company that keeps real books. Its owner gets in through an invitation.
  module Companies
    extend self

    AGENTS = [
      {id: "agent-payables", name: "Payables agent", role: "Reads bills"},
      {id: "agent-bank", name: "Bank agent", role: "Matches the bank"},
    ]
    LONGEST_NAME = 80
    # Automatic work is off until an owner turns it on, and the limits are careful until then.
    AUTO_LIMIT          =    100_00_i64
    MIN_CONFIDENCE      =            90
    DUAL_APPROVAL_ABOVE = 10_000_00_i64

    def create(name : String, owner : String, email : String) : {Int64, String}
      DATABASE.transaction do
        org_id = DATABASE.insert.into(:organizations).values(
          name: name, auto_limit_cents: AUTO_LIMIT, min_confidence: MIN_CONFIDENCE, dual_approval_above_cents: DUAL_APPROVAL_ABOVE,
          sales_tax_bps: 0, bank_opening_cents: 0_i64, bank_balance_cents: 0_i64, invoices_before: 0, auto_post: false, auto_match: false, send_reminders: false, color: LetterheadDesk::COLORS.first,
        ).last_insert_id
        add_chart(org_id)
        AGENTS.each do |agent|
          DATABASE.insert.into(:people).values(org_id: org_id, id: agent[:id], name: agent[:name], role: agent[:role], kind: "agent").commit
        end
        person_id = add_person(org_id, owner, email, AccessLevel::OWNER)
        Books.view(org_id, &.open_months_ahead)
        {org_id, person_id}
      end || raise "The company could not be created"
    end

    def add_chart(org_id : Int64) : Nil
      Chart::ACCOUNTS.each do |account|
        DATABASE.insert.into(:accounts)
          .values(org_id: org_id, code: account.code, name: account.name, category: account.category, normal_side: account.normal_side).commit
      end
    end

    # Whether the address signs in somewhere else is not said here: whoever invites could ask about anybody.
    def add_person(org_id : Int64, name : String, email : String, access : AccessLevel) : String
      email = email.strip.downcase
      Northstar.refuse("invalid_input", "This is not an email address.") unless CompanyDesk.email?(email)
      # It is printed in a mail to an address somebody typed.
      name = Names.clean(name, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give their name, up to #{LONGEST_NAME} characters and without a link.")
      here = DATABASE.query.from(:people).select(:id).where(org_id: org_id, email: email, kind: "human", left_at: nil).first(as: String)
      Northstar.refuse("email_taken", "Somebody here has this address already.") if here
      id = "person-#{Random::Secure.hex(6)}"
      DATABASE.insert.into(:people)
        .values(org_id: org_id, id: id, name: name, role: access.to_s.capitalize, kind: "human", access: access.to_s, email: email).commit
      id
    end
  end
end
