module Northstar
  # Bills, and what was paid of them.
  class Books
    def bill(id : String) : Bill?
      Records::Bill.of(org_id).where(id: id).first(as: Bill)
    end

    # How far back a vendor's bills say anything about the next one.
    RECENT_BILLS = 12

    # A vendor's last bills that count, the newest first. One from the opening balances may be the rest of a larger bill,
    # so it says nothing about what is usual.
    def recent_bills(vendor_id : String) : Array(Bill)
      Queries::VendorHistory.recent_bills(org_id, vendor_id, RECENT_BILLS)
    end

    # Another bill of this vendor with the same number.
    def duplicate_of(proposal : Proposal) : Bill?
      Records::Bill.of(org_id).where(vendor_id: proposal.vendor_id, voided: false).where("lower(number) = lower(?)", proposal.bill_number)
        .where("proposal_id IS DISTINCT FROM ?", proposal.id).first(as: Bill)
    end

    # Whether another bill of this vendor may be the same one again.
    def similar_bill?(proposal : Proposal) : Bool
      Queries::LookAlikes.bill?(org_id, proposal)
    end

    # A bill of this vendor that counts and has this number.
    def bill_numbered(vendor_id : String, number : String) : Bill?
      Records::Bill.of(org_id).where(vendor_id: vendor_id, voided: false).where("lower(number) = lower(?)", number).first(as: Bill)
    end

    def add_bill(bill : Bill) : Nil
      Records::Bill.add(
        org_id, id: bill.id, vendor_id: bill.vendor_id, number: bill.number, bill_date: bill.bill_date,
        due_date: bill.due_date, amount_cents: bill.amount, paid_cents: bill.paid, account: bill.account,
        voided: bill.voided, entry_id: bill.entry_id, proposal_id: bill.proposal_id, revision: bill.revision, opening: bill.opening, split: json(bill.split),
        credited_cents: bill.credited,
      )
    end

    # Only what has been paid ever changes, and whether the bill still counts.
    def save_bill(bill : Bill) : Nil
      Records::Bill.change(org_id).where(id: bill.id).set(paid_cents: bill.paid, credited_cents: bill.credited, revision: bill.revision).commit
    end

    def void_bill(bill : Bill) : Nil
      Records::Bill.change(org_id).where(id: bill.id).set(voided: true, revision: bill.revision + 1).commit
    end

    def add_bill_payment(payment : BillPayment) : Nil
      Records::BillPayment.add(
        org_id, id: payment.id, bill_id: payment.bill_id, on_date: payment.on, amount_cents: payment.amount,
        entry_id: payment.entry_id, bank_line_id: payment.bank_line_id, via: payment.via.try(&.to_s),
        returned_on: payment.returned_on, returned_line_id: payment.returned_line_id, by_card: payment.by_card,
      )
    end

    # Nil for one that was taken back.
    def bill_payment(id : String) : BillPayment?
      Records::BillPayment.of(org_id).where(id: id, reversal_id: nil).first(as: BillPayment)
    end

    # What a bank line posted when it brought a payment back, and what took that back again.
    def add_return(payment_id : String, entry : JournalEntry) : Nil
      Records::BillPaymentReturn.add(org_id, payment_id: payment_id, entry_id: entry.id)
    end

    def take_back_return(entry : JournalEntry, reversal : JournalEntry) : Nil
      Records::BillPaymentReturn.change(org_id).set(reversal_id: reversal.id).where(entry_id: entry.id).commit
    end

    # Notes that it came back, or that it did not after all.
    def save_return(payment : BillPayment) : Nil
      Records::BillPayment.change(org_id).where(id: payment.id).set(returned_on: payment.returned_on, returned_line_id: payment.returned_line_id).commit
    end

    def mark_payment(payment : BillPayment) : Nil
      Records::BillPayment.change(org_id).where(id: payment.id).set(by_card: payment.by_card).commit
    end

    def payment_returned_by(line : BankLine) : BillPayment?
      Records::BillPayment.of(org_id).where(returned_line_id: line.id).first(as: BillPayment)
    end

    # Whether a payment this line took came back since.
    def returned_since?(line : BankLine) : Bool
      Records::BillPayment.of(org_id).where(bank_line_id: line.id, reversal_id: nil).where("returned_on IS NOT NULL").exists?
    end

    def take_back_bill_payment(id : String, reversal : JournalEntry) : Nil
      Records::BillPayment.change(org_id).where(id: id).set(reversal_id: reversal.id).commit
    end
  end
end
