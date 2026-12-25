require "./posting"

module Northstar
  # Writes down a credit that came without a file. No document shows that it exists, so a large one is for an owner.
  class VendorCredits::CreateService
    include CommandService
    include VendorCredits::Posting

    LONGEST_NUMBER =  60
    LONGEST_REASON = 200
    TYPED_WINDOW   = 30.days
    # Those that come from the queue are named after their proposal, so a typed one can never take their place.
    ID = /\Avc-[A-Za-z0-9-]{1,60}\z/

    def call(typed : VendorCredit) : VendorCredits::ChangeResponse
      credit = checked(typed)
      if known = @books.credit_numbered(credit.vendor_id, credit.number)
        Northstar.refuse("duplicate_bill", "Credit #{known.number} is already in the books.")
      end
      # Several small ones count as the one they add up to, whoever typed them in.
      OwnersLimit.check(@books, @actor_id, @books.credits_typed_since(credit.vendor_id, @now - TYPED_WINDOW) + credit.amount)
      # The paper keeps its own day, also when that month is locked.
      recorded, entry = post_credit(credit, @books.period_open?(credit.on) ? credit.on : Dates.of(@now))
      VendorCredits::ChangeResponse.new(did: "record_vendor_credit", credit: recorded, entry: entry)
    end

    private def checked(typed : VendorCredit) : VendorCredit
      Northstar.refuse("not_found", "This vendor does not exist.") unless @books.vendor(typed.vendor_id)
      Northstar.refuse("invalid_input", "This credit cannot be entered again.") if !ID.matches?(typed.id) || @books.vendor_credit(typed.id)
      number = Names.line(typed.number, LONGEST_NUMBER) || Northstar.refuse("invalid_input", "Enter the credit's number, up to #{LONGEST_NUMBER} characters.")
      reason = Names.line(typed.reason, LONGEST_REASON) || Northstar.refuse("invalid_input", "Say what the credit is for, in up to #{LONGEST_REASON} characters.")
      Northstar.refuse("invalid_input", "The amount must be above zero.") if typed.amount <= 0
      Northstar.refuse("invalid_input", "This is more than one credit can be for.") if typed.amount > Money::MOST
      account, split = typed.settled_charge(@books.chart, "credit")
      Northstar.refuse("invalid_input", "A credit cannot be dated in the future.") if typed.on > Dates.of(@now)
      typed.copy_with(number: number, reason: reason, account: account, split: split)
    end
  end
end
