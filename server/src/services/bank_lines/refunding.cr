module Northstar
  # Vendors that send the money of their credits.
  module BankLines::Refunding
    private def take_refund(line : BankLine, allocations : Array(CreditAllocation)) : JournalEntry
      Northstar.refuse("invalid_input", "Money going out does not pay a credit out.") unless line.inward?
      check_choices(allocations.map(&.credit_id), "The same credit is chosen twice.")
      credits = allocations.map { |allocation| {refundable(allocation), allocation.amount} }
      check_amounts(line, allocations.map(&.amount))
      entry = post(line, SourceType::SETTLEMENT, [JournalLine.debit("1010", line.size), JournalLine.credit("2010", line.size)])
      credits.each do |credit, amount|
        refund = CreditRefund.new(id: "#{credit.id}-#{line.id}-r#{line.revision}", on: entry.posting_date, amount: amount, line_id: line.id, entry_id: entry.id)
        @books.add_credit_refund(credit.id, refund)
        @books.save_vendor_credit(credit.copy_with(refunds: credit.refunds + [refund], revision: credit.revision + 1))
      end
      entry
    end

    private def refundable(allocation : CreditAllocation) : VendorCredit
      credit = @books.vendor_credit(allocation.credit_id) || Northstar.refuse("not_found", "One of these credits does not exist.")
      Northstar.refuse("invalid_input", "The amount must be above zero.") if allocation.amount <= 0
      return credit if allocation.amount <= credit.left
      Northstar.refuse("overpaid", "Only #{Money.format(credit.left)} is left of credit #{credit.number}.")
    end

    # As if the line had paid none of it out.
    private def owe_again(credit : VendorCredit, line : BankLine) : Nil
      @books.save_vendor_credit(credit.copy_with(refunds: credit.refunds.reject(&.line_id.==(line.id)), revision: credit.revision + 1))
    end
  end
end
