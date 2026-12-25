require "./changing"

module Northstar
  # Lets a credit pay part of a bill of the same vendor. A person decides it.
  class VendorCredits::UseService
    include CommandService
    include VendorCredits::Changing

    def call(id : String, revision : Int32, bill_id : String, amount : Cents) : VendorCredits::ChangeResponse
      credit = credit(id, revision)
      bill = bill_for(credit, bill_id)
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(credit.left)} is left of this credit.") if amount > credit.left
      Northstar.refuse("overpaid", "Only #{Money.format(bill.due)} is still owed.") if amount > bill.due
      use = CreditUse.new(id: "use-#{credit.id}-#{credit.revision}", on: Dates.of(@now), bill_id: bill.id, amount: amount)
      @books.add_credit_use(credit.id, use)
      finish("use_vendor_credit", credit.copy_with(uses: credit.uses + [use]), bill, amount)
    end

    # What is sent for a bill was agreed on with what it owed then.
    private def bill_for(credit : VendorCredit, id : String) : Bill
      bill = @books.bill(id) || Northstar.refuse("not_found", "This bill does not exist.")
      Northstar.refuse("wrong_state", "This bill was taken back.") if bill.voided
      Northstar.refuse("invalid_input", "This credit is from another vendor.") if bill.vendor_id != credit.vendor_id
      if number = @books.reserved_in(bill.id)
        Northstar.refuse("wrong_state", "This bill is in payment #{number}, which was not sent yet. Cancel that first.")
      end
      bill
    end
  end
end
