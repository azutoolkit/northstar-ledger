module Northstar
  # Which rows to send. Books that go back years are far too much to send, so this picks the work that is open, or one
  # page of history, with whatever the rules and the drawers look at. `src/ledger/working-set.ts` in the interface has
  # the same rules, and the walks hold both sides to the same rows.
  class Books::Selection
    enum List
      Journal
      Bills
      Proposals
      Invoices
      BankLines
      CardBatches
      BillPayments
      Sweeps
      Payouts
      Movements
      VendorCredits
      Deposits
      DepositRequests
    end

    TABLES = {
      List::Journal => "journal_entries", List::Bills => "bills", List::Proposals => "proposals", List::Invoices => "invoices",
      List::BankLines => "bank_lines", List::CardBatches => "card_batches", List::BillPayments => "bill_payments", List::Sweeps => "sweeps",
      List::Payouts => "payouts", List::Movements => "movements", List::VendorCredits => "vendor_credits", List::Deposits => "deposits",
      List::DepositRequests => "deposit_requests",
    }

    # How long what was posted without a person stays at hand.
    AT_HAND = 48.hours

    NEWEST_BILL = %(bill_date DESC, id COLLATE "C" DESC)
    WAITING     = "bank_line_id IS NULL"
    # Of money between the bank and Plaid.
    MOVED = "failed_on IS NULL"
    # Of a payment: it was not taken back.
    STANDS = "reversal_id IS NULL"

    # Where only one person may approve, nothing counts together.
    APPROVERS = "SELECT count(*) FROM people WHERE org_id = $1 AND left_at IS NULL AND access IN ('OWNER', 'BOOKKEEPER')"

    getter chosen : Hash(List, Set(String)) = List.values.to_h { |list| {list, Set(String).new} }

    def initialize(@org_id : Int64)
    end

    # The part of the books that matters now.
    def add_open_work(now : Time, closing : Period?) : Nil
      lines = found(List::BankLines, "match IS NULL")
      add_proposals found(List::Proposals, "status = 'PENDING' OR (status = 'AUTO_APPLIED' AND decided_at >= $2)", now - AT_HAND)
      add_bills found(List::Bills, "NOT voided AND paid_cents + COALESCE(credited_cents, 0) < amount_cents")
      add_credits found(List::VendorCredits, "NOT voided AND settled_cents < amount_cents")
      add_deposits found(List::Deposits, "NOT voided AND settled_cents < amount_cents")
      add_requests found(List::DepositRequests, "NOT withdrawn AND deposit_id IS NULL")
      add_invoices found(List::Invoices, <<-SQL)
        state = 'DRAFT' OR (state = 'ISSUED' AND paid_cents + credited_cents + COALESCE(deposited_cents, 0) < total_cents) OR
          id IN (SELECT invoice_id FROM invoice_payments WHERE org_id = $1 AND #{WAITING} AND #{STANDS})
        SQL
      add_bank_lines lines
      add_habits lines
      add List::CardBatches, WAITING
      add List::Sweeps, "#{WAITING} AND #{MOVED}"
      add_paid_bills "#{WAITING} AND #{STANDS} AND via IS DISTINCT FROM 'PLAID'"
      add_paid_bills <<-SQL, lines
        id IN (SELECT payment.id FROM bank_lines line JOIN bill_payments payment ON #{Queries::PaymentRuns::RETURNABLE} WHERE line.org_id = $1 AND line.id = ANY($2))
        SQL
      add_payouts found(List::Payouts, "(#{WAITING} AND status = 'SENT') OR (bank_line_id IS NOT NULL AND left_cents <> 0 AND passed_on IS NULL)")
      add_movements found(List::Movements, WAITING)
      add_bills_around(closing) if closing
    end

    # Documents, with everything their drawers show and everything a command on them needs.
    def add_in_full(list : List, ids : Array(String)) : Nil
      case list
      when .journal?          then add_entries(ids)
      when .bills?            then add_bills(ids)
      when .invoices?         then add_invoices(ids)
      when .bank_lines?       then add_bank_lines(ids)
      when .proposals?        then add_proposals(ids)
      when .vendor_credits?   then add_credits(ids)
      when .deposits?         then add_deposits(ids)
      when .deposit_requests? then add_requests(ids)
      else                         raise ArgumentError.new("#{list} have no drawer")
      end
    end

    # Rows and nothing else.
    def add(list : List, condition : String, *args) : Nil
      chosen[list].concat found(list, condition, *args)
    end

    # With what they came from, and the entries they reverse or are reversed by.
    private def add_entries(ids : Array(String)) : Nil
      add List::Journal, "id = ANY($2) OR reverses_id = ANY($2)", ids
      add List::Journal, "id IN (SELECT reverses_id FROM journal_entries WHERE org_id = $1 AND id = ANY($2))", ids
      sources = "id IN (SELECT source_id FROM journal_entries WHERE org_id = $1 AND id = ANY($2))"
      bills = found(List::Bills, sources, ids)
      chosen[List::Bills].concat bills
      credits = found(List::VendorCredits, sources, ids)
      chosen[List::VendorCredits].concat credits
      add List::Proposals, "id IN (SELECT proposal_id FROM bills WHERE org_id = $1 AND id = ANY($2))", bills
      add List::Proposals, "id IN (SELECT proposal_id FROM vendor_credits WHERE org_id = $1 AND id = ANY($2))", credits
      add List::Invoices, sources, ids
      add List::BankLines, sources, ids
      add_movements found(List::Movements, sources, ids)
    end

    # With what they posted, their invoices, what was given back on those before, and what gives them back.
    private def add_movements(ids : Array(String)) : Nil
      add List::Movements, "id = ANY($2)", ids
      add_posted ids
      about = "(SELECT invoice_id FROM movements WHERE org_id = $1 AND id = ANY($2))"
      add List::Invoices, "id IN #{about}", ids
      add List::Movements, "invoice_id IN #{about}", ids
      deposited = found(List::Deposits, "id IN (SELECT deposit_id FROM movements WHERE org_id = $1 AND id = ANY($2))", ids)
      chosen[List::Deposits].concat deposited
      add_requests_paid_by deposited
      add List::Movements, "payment_id = ANY($2)", ids
      add List::DepositRequests, "id IN (SELECT request_id FROM movements WHERE org_id = $1 AND id = ANY($2))", ids
    end

    # With all they contain, and the payout before each.
    private def add_payouts(ids : Array(String)) : Nil
      add List::Payouts, "id = ANY($2) OR id IN (SELECT previous_id FROM payouts WHERE org_id = $1 AND id = ANY($2))", ids
      add List::Invoices, "id IN (SELECT invoice_id FROM invoice_payments WHERE org_id = $1 AND payout_id = ANY($2))", ids
      add_movements found(List::Movements, "payout_id = ANY($2)", ids)
    end

    private def add_bills(ids : Array(String)) : Nil
      add List::Bills, "id = ANY($2)", ids
      add List::BillPayments, "bill_id = ANY($2) AND #{STANDS}", ids
      add_posted ids
      add List::Journal, "id IN (SELECT entry_id FROM bills WHERE org_id = $1 AND id = ANY($2))", ids
      add List::VendorCredits, "id IN (SELECT credit_id FROM vendor_credit_uses WHERE org_id = $1 AND bill_id = ANY($2) AND taken_back_on IS NULL)", ids
    end

    # With what they posted, and the bills they are used on.
    private def add_credits(ids : Array(String)) : Nil
      add List::VendorCredits, "id = ANY($2)", ids
      add_posted ids
      add List::Journal, "id IN (SELECT entry_id FROM vendor_credit_refunds WHERE org_id = $1 AND credit_id = ANY($2) AND reversal_id IS NULL)", ids
      add List::Bills, "id IN (SELECT bill_id FROM vendor_credit_uses WHERE org_id = $1 AND credit_id = ANY($2) AND taken_back_on IS NULL)", ids
    end

    # With the deposits that paid them, and money that was meant for them.
    private def add_requests(ids : Array(String)) : Nil
      add List::DepositRequests, "id = ANY($2)", ids
      add List::Deposits, "id IN (SELECT deposit_id FROM deposit_requests WHERE org_id = $1 AND id = ANY($2))", ids
      add List::Movements, "request_id = ANY($2)", ids
    end

    private def add_requests_paid_by(deposits : Array(String)) : Nil
      add List::DepositRequests, "deposit_id = ANY($2)", deposits
    end

    # With what they posted, the invoices they are used on, and the requests they paid.
    private def add_deposits(ids : Array(String)) : Nil
      add List::Deposits, "id = ANY($2)", ids
      add List::Journal, <<-SQL, ids
        id IN (
          SELECT entry_id FROM deposits WHERE org_id = $1 AND id = ANY($2)
          UNION ALL SELECT entry_id FROM deposit_uses WHERE org_id = $1 AND deposit_id = ANY($2) AND reversal_id IS NULL
          UNION ALL SELECT entry_id FROM deposit_refunds WHERE org_id = $1 AND deposit_id = ANY($2) AND reversal_id IS NULL
        )
        SQL
      add List::Invoices, "id IN (SELECT invoice_id FROM deposit_uses WHERE org_id = $1 AND deposit_id = ANY($2) AND reversal_id IS NULL)", ids
      add_requests_paid_by ids
    end

    private def add_invoices(ids : Array(String)) : Nil
      add List::Invoices, "id = ANY($2)", ids
      add_posted ids
      add List::Journal, "id IN (SELECT entry_id FROM invoices WHERE org_id = $1 AND id = ANY($2))", ids
      add List::Payouts, "id IN (SELECT payout_id FROM invoice_payments WHERE org_id = $1 AND invoice_id = ANY($2))", ids
      add List::Movements, "invoice_id = ANY($2)", ids
      add List::Deposits, "id IN (SELECT deposit_id FROM deposit_uses WHERE org_id = $1 AND invoice_id = ANY($2) AND reversal_id IS NULL)", ids
    end

    # With what they settled, and the lines that take them back or that they take back.
    private def add_bank_lines(ids : Array(String)) : Nil
      add List::BankLines, "id = ANY($2) OR takes_back = ANY($2)", ids
      add List::BankLines, "id IN (SELECT takes_back FROM bank_lines WHERE org_id = $1 AND id = ANY($2))", ids
      add_posted ids
      add List::Journal, <<-SQL, ids
        id IN (SELECT jsonb_array_elements_text(match -> 'entryIds') FROM bank_lines WHERE org_id = $1 AND id = ANY($2) AND match IS NOT NULL)
        SQL
      add List::Invoices, "id IN (SELECT invoice_id FROM invoice_payments WHERE org_id = $1 AND bank_line_id = ANY($2) AND #{STANDS})", ids
      add List::CardBatches, "bank_line_id = ANY($2)", ids
      add List::Sweeps, "bank_line_id = ANY($2)", ids
      add_paid_bills "(bank_line_id = ANY($2) OR returned_line_id = ANY($2)) AND #{STANDS}", ids
      add_payouts found(List::Payouts, "bank_line_id = ANY($2)", ids)
      add List::VendorCredits, "id IN (SELECT credit_id FROM vendor_credit_refunds WHERE org_id = $1 AND line_id = ANY($2) AND reversal_id IS NULL)", ids
      deposits = found(List::Deposits, "line_id = ANY($2) OR id IN (SELECT deposit_id FROM deposit_refunds WHERE org_id = $1 AND line_id = ANY($2) AND reversal_id IS NULL)", ids)
      chosen[List::Deposits].concat deposits
      add_requests_paid_by deposits
    end

    # With the bills they are judged by, and what they became.
    private def add_proposals(ids : Array(String)) : Nil
      add List::Proposals, "id = ANY($2)", ids
      became = found(List::Bills, "id IN (SELECT bill_id FROM proposals WHERE org_id = $1 AND id = ANY($2))", ids)
      chosen[List::Bills].concat became
      add_posted became
      credits = found(List::VendorCredits, "id IN (SELECT credit_id FROM proposals WHERE org_id = $1 AND id = ANY($2))", ids)
      chosen[List::VendorCredits].concat credits
      add_posted credits
      chosen[List::Bills].concat ids_from(<<-SQL, ids)
        SELECT recent.id FROM (SELECT DISTINCT vendor_id FROM proposals WHERE org_id = $1 AND id = ANY($2)) AS judged
        CROSS JOIN LATERAL (
          SELECT id FROM bills WHERE org_id = $1 AND vendor_id = judged.vendor_id AND NOT voided AND opening IS NULL ORDER BY #{NEWEST_BILL} LIMIT #{Books::RECENT_BILLS}
        ) AS recent
        SQL
      chosen[List::Bills].concat ids_from(<<-SQL, ids)
        SELECT bill.id FROM proposals proposal
        JOIN bills bill ON bill.org_id = proposal.org_id AND bill.vendor_id = proposal.vendor_id AND NOT bill.voided
          AND lower(bill.number) = lower(proposal.bill_number) AND bill.proposal_id IS DISTINCT FROM proposal.id
        WHERE proposal.org_id = $1 AND proposal.id = ANY($2) AND proposal.kind IS NULL
        SQL
      add_similar ids
      add_similar_credits ids
    end

    # What may be the same bill again, and what counts together with them for the two-person limit.
    private def add_similar(ids : Array(String)) : Nil
      chosen[List::Bills].concat ids_from(<<-SQL, ids)
        SELECT other.id FROM proposals one
        JOIN bills other ON other.org_id = one.org_id AND other.vendor_id = one.vendor_id AND NOT other.voided
          AND other.proposal_id IS DISTINCT FROM one.id AND #{Queries::LookAlikes.similar("one", "other", "number")}
        WHERE one.org_id = $1 AND one.id = ANY($2) AND one.kind IS NULL
        SQL
      chosen[List::Proposals].concat ids_from(<<-SQL, ids)
        SELECT other.id FROM proposals one
        JOIN proposals other ON other.org_id = one.org_id AND other.vendor_id = one.vendor_id AND other.id <> one.id
          AND other.kind IS NOT DISTINCT FROM one.kind AND other.status IN ('PENDING', 'REJECTED') AND #{Queries::LookAlikes.similar("one", "other", "bill_number")}
        WHERE one.org_id = $1 AND one.id = ANY($2)
        SQL
      chosen[List::Proposals].concat ids_from(<<-SQL, ids)
        SELECT DISTINCT found FROM (#{Queries::Alongside::COUNTED}) counted
        CROSS JOIN LATERAL unnest(ARRAY[one_known, CASE WHEN same OR (one_known IS NULL AND known IS NULL) THEN id WHEN one_known IS NULL THEN known END])
          AS found
        WHERE found IS NOT NULL AND (#{APPROVERS}) > 1
        SQL
    end

    # The one with the same number, too.
    private def add_similar_credits(ids : Array(String)) : Nil
      chosen[List::VendorCredits].concat ids_from(<<-SQL, ids)
        SELECT other.id FROM proposals one
        JOIN vendor_credits other ON other.org_id = one.org_id AND other.vendor_id = one.vendor_id AND NOT other.voided AND other.proposal_id IS DISTINCT FROM one.id
          AND (lower(other.number) = lower(one.bill_number) OR #{Queries::LookAlikes.similar("one", "other", "number", "on_date")})
        WHERE one.org_id = $1 AND one.id = ANY($2) AND one.kind = 'CREDIT'
        SQL
    end

    private def add_paid_bills(condition : String, *args) : Nil
      payments = found(List::BillPayments, condition, *args)
      chosen[List::BillPayments].concat payments
      add List::Bills, "id IN (SELECT bill_id FROM bill_payments WHERE org_id = $1 AND id = ANY($2))", payments
    end

    # Every entry these documents have posted.
    private def add_posted(ids : Array(String)) : Nil
      add List::Journal, "source_id = ANY($2)", ids
    end

    # The newest line like each of these that went straight to an account.
    private def add_habits(ids : Array(String)) : Nil
      chosen[List::BankLines].concat ids_from(<<-SQL, ids)
        SELECT habit.id FROM (
          SELECT DISTINCT plain_words(description) AS words, amount_cents > 0 AS inward FROM bank_lines WHERE org_id = $1 AND id = ANY($2)
        ) AS line
        CROSS JOIN LATERAL (#{Queries::BankLinks.habit("line.words", "line.inward")}) AS habit
        SQL
    end

    # One bill per vendor and month, around the month to close: enough to see whose bill is missing.
    private def add_bills_around(closing : Period) : Nil
      chosen[List::Bills].concat ids_from(<<-SQL, closing.start.shift(months: -2), closing.end)
        SELECT DISTINCT ON (vendor_id, date_trunc('month', bill_date)) id FROM bills
        WHERE org_id = $1 AND NOT voided AND bill_date BETWEEN $2::date AND $3::date
        ORDER BY vendor_id, date_trunc('month', bill_date), #{NEWEST_BILL}
        SQL
    end

    private def found(list : List, condition : String, *args) : Array(String)
      ids_from("SELECT id FROM #{TABLES[list]} WHERE org_id = $1 AND (#{condition})", *args)
    end

    # Statements are written here in full, and values only ever go in as arguments.
    private def ids_from(sql : String, *args) : Array(String)
      Queries.all(@org_id, sql, *args, as: String)
    end
  end
end
