module Northstar
  # Bills, credits and proposals that may be the same one again: the same number written another way, or the same amount on
  # the same day under another number.
  module Queries::LookAlikes
    extend self

    # `one` and `other` are tables or their names in the query.
    def similar(one : String, other : String, other_number : String, other_day : String = "bill_date") : String
      <<-SQL
        ((plain_number(#{one}.bill_number) <> '' AND plain_number(#{one}.bill_number) = plain_number(#{other}.#{other_number}))
          OR (#{one}.amount_cents = #{other}.amount_cents AND #{one}.bill_date = #{other}.#{other_day}))
        SQL
    end

    def bill?(org_id : Int64, proposal : Proposal) : Bool
      Queries.any?(org_id, <<-SQL, *on_paper(proposal))
        SELECT 1 FROM bills other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND NOT other.voided AND other.proposal_id IS DISTINCT FROM $3
          AND #{similar("one", "other", "number")} LIMIT 1
        SQL
    end

    def credit?(org_id : Int64, proposal : Proposal) : Bool
      Queries.any?(org_id, <<-SQL, *on_paper(proposal))
        SELECT 1 FROM vendor_credits other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND NOT other.voided AND other.proposal_id IS DISTINCT FROM $3
          AND #{similar("one", "other", "number", "on_date")} LIMIT 1
        SQL
    end

    # One that waits or was rejected.
    def proposal?(org_id : Int64, proposal : Proposal) : Bool
      Queries.any?(org_id, <<-SQL, *on_paper(proposal), proposal.kind.try(&.to_s))
        SELECT 1 FROM proposals other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND other.id <> $3 AND other.status IN ('PENDING', 'REJECTED')
          AND other.kind IS NOT DISTINCT FROM $7::text
          AND #{similar("one", "other", "bill_number")} LIMIT 1
        SQL
    end

    private ON_PAPER = "(SELECT $4::text AS bill_number, $5::bigint AS amount_cents, $6::date AS bill_date)"

    private def on_paper(proposal : Proposal)
      {proposal.vendor_id, proposal.id, proposal.bill_number, proposal.amount, proposal.bill_date}
    end
  end
end
