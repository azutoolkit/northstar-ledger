module Northstar
  # A bill somebody typed in, because there is no document. Whoever typed it is one of us, so it has to be whole: nothing is guessed
  # as it is for a document that was read.
  module Documents::TypedBill
    extend self

    # Made by the interface for each bill. Without it, typing a bill again after it was rejected would only find the old one.
    MARK = /\A[A-Za-z0-9-]{8,64}\z/

    def checked(facts : BillFacts, chart : Chart, vendor : Vendor?) : BillFacts
      refuse("This bill cannot be added again.") unless facts.typed.try(&.matches?(MARK))
      refuse("A credit is written down under Add a credit.") if facts.credit?
      refuse("This vendor is not in these books.") if facts.vendor_id && vendor.nil?
      name = vendor.try(&.name) || Names.clean(facts.vendor, Vendors::Terms::LONGEST_NAME) || refuse("Give the vendor a name, without a link.")
      refuse("The bill is due before its date.") if facts.due_date.try(&.<(facts.bill_date))
      charge(facts, chart)
      # Where to pay is entered and confirmed with the vendor.
      facts.copy_with(vendor: name, bank_last4: nil, purchase_order: nil)
    end

    private def charge(facts : BillFacts, chart : Chart) : Nil
      parts = facts.lines.map { |line| Part.new(account: line.account || refuse("Choose an account for each line."), amount: line.amount) }
      refuse("Each line must be above zero.") if parts.any?(&.amount.<=(0))
      refuse("The lines must come to the amount of the bill.") if parts.sum(&.amount) != facts.amount
      if wrong = parts.find { |part| !chart.billable?(part.account) }
        refuse("A bill cannot be charged to #{chart.open(wrong.account).name}.")
      end
      _, split = Charge.over(parts)
      refuse("A bill can be split over at most #{Charge::MOST_PARTS} accounts.") if split && split.size > Charge::MOST_PARTS
    end

    private def refuse(message : String) : NoReturn
      Northstar.refuse("invalid_input", message)
    end
  end
end
