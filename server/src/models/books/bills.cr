module Northstar
  # Bills, and what was paid of them.
  class Books
    def bill(id : String) : Bill?
      rows(:bills).where(id: id).first(as: Bill)
    end

    # How far back a vendor's bills say anything about the next one.
    RECENT_BILLS = 12

    # A vendor's last bills that count, the newest first. One from the opening balances may be the rest of a larger bill,
    # so it says nothing about what is usual.
    def recent_bills(vendor_id : String) : Array(Bill)
      ids = ids_from(<<-SQL, vendor_id)
        SELECT id FROM bills WHERE org_id = $1 AND vendor_id = $2 AND NOT voided AND opening IS NULL ORDER BY bill_date DESC, id COLLATE "C" DESC LIMIT #{RECENT_BILLS}
        SQL
      ids.compact_map { |id| bill(id) }
    end

    # Another bill of this vendor with the same number.
    def duplicate_of(proposal : Proposal) : Bill?
      ids_from(<<-SQL, proposal.vendor_id, proposal.bill_number, proposal.id).first?.try { |id| bill(id) }
        SELECT id FROM bills
        WHERE org_id = $1 AND vendor_id = $2 AND lower(number) = lower($3) AND NOT voided AND proposal_id IS DISTINCT FROM $4
        SQL
    end

    # The same number written another way, or the same amount on the same day under another number. `one` and `other` are
    # tables or their names in the query.
    def self.similar(one : String, other : String, other_number : String, other_day : String = "bill_date") : String
      <<-SQL
        ((plain_number(#{one}.bill_number) <> '' AND plain_number(#{one}.bill_number) = plain_number(#{other}.#{other_number}))
          OR (#{one}.amount_cents = #{other}.amount_cents AND #{one}.bill_date = #{other}.#{other_day}))
        SQL
    end

    # Whether another bill of this vendor may be the same one again.
    def similar_bill?(proposal : Proposal) : Bool
      any?(<<-SQL, *on_paper(proposal))
        SELECT 1 FROM bills other, #{ON_PAPER} AS one
        WHERE other.org_id = $1 AND other.vendor_id = $2 AND NOT other.voided AND other.proposal_id IS DISTINCT FROM $3
          AND #{Books.similar("one", "other", "number")} LIMIT 1
        SQL
    end

    ON_PAPER = "(SELECT $4::text AS bill_number, $5::bigint AS amount_cents, $6::date AS bill_date)"

    private def on_paper(proposal : Proposal)
      {proposal.vendor_id, proposal.id, proposal.bill_number, proposal.amount, proposal.bill_date}
    end

    # A bill of this vendor that counts and has this number.
    def bill_numbered(vendor_id : String, number : String) : Bill?
      rows(:bills).where(vendor_id: vendor_id, voided: false).where("lower(number) = lower(?)", number).first(as: Bill)
    end

    def add_bill(bill : Bill) : Nil
      DATABASE.insert.into(:bills).values(
        org_id: org_id, id: bill.id, vendor_id: bill.vendor_id, number: bill.number, bill_date: bill.bill_date,
        due_date: bill.due_date, amount_cents: bill.amount, paid_cents: bill.paid, account: bill.account,
        voided: bill.voided, entry_id: bill.entry_id, proposal_id: bill.proposal_id, revision: bill.revision, opening: bill.opening, split: json(bill.split),
        credited_cents: bill.credited,
      ).commit
    end

    # Only what has been paid ever changes, and whether the bill still counts.
    def save_bill(bill : Bill) : Nil
      update(:bills, bill.id).set(paid_cents: bill.paid, credited_cents: bill.credited, revision: bill.revision).commit
    end

    def void_bill(bill : Bill) : Nil
      update(:bills, bill.id).set(voided: true, revision: bill.revision + 1).commit
    end

    def add_bill_payment(payment : BillPayment) : Nil
      DATABASE.insert.into(:bill_payments).values(
        org_id: org_id, id: payment.id, bill_id: payment.bill_id, on_date: payment.on, amount_cents: payment.amount,
        entry_id: payment.entry_id, bank_line_id: payment.bank_line_id, via: payment.via.try(&.to_s),
        returned_on: payment.returned_on, returned_line_id: payment.returned_line_id, by_card: payment.by_card,
      ).commit
    end

    # Nil for one that was taken back.
    def bill_payment(id : String) : BillPayment?
      rows(:bill_payments).where(id: id, reversal_id: nil).first(as: BillPayment)
    end

    # What a bank line posted when it brought a payment back, and what took that back again.
    def add_return(payment_id : String, entry : JournalEntry) : Nil
      DATABASE.insert.into(:bill_payment_returns).values(org_id: org_id, payment_id: payment_id, entry_id: entry.id).commit
    end

    def take_back_return(entry : JournalEntry, reversal : JournalEntry) : Nil
      DATABASE.update.table(:bill_payment_returns).set(reversal_id: reversal.id).where(org_id: org_id, entry_id: entry.id).commit
    end

    # Notes that it came back, or that it did not after all.
    def save_return(payment : BillPayment) : Nil
      update(:bill_payments, payment.id).set(returned_on: payment.returned_on, returned_line_id: payment.returned_line_id).commit
    end

    def mark_payment(payment : BillPayment) : Nil
      update(:bill_payments, payment.id).set(by_card: payment.by_card).commit
    end

    def payment_returned_by(line : BankLine) : BillPayment?
      rows(:bill_payments).where(returned_line_id: line.id).first(as: BillPayment)
    end

    # Whether a payment this line took came back since.
    def returned_since?(line : BankLine) : Bool
      any?("SELECT 1 FROM bill_payments WHERE org_id = $1 AND bank_line_id = $2 AND returned_on IS NOT NULL AND reversal_id IS NULL LIMIT 1", line.id)
    end

    def take_back_bill_payment(id : String, reversal : JournalEntry) : Nil
      update(:bill_payments, id).set(reversal_id: reversal.id).commit
    end
  end
end
