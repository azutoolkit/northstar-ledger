module Northstar
  # What may be written down about a customer.
  module Customers::Terms
    private def email(typed : String?) : String?
      email = typed.try(&.strip.downcase).presence
      Northstar.refuse("invalid_input", "This is not an email address.") if email && !Contact.email?(email)
      email
    end

    private def terms(days : Int32) : Int32
      Northstar.refuse("invalid_input", "Give them between 0 and 365 days to pay.") unless 0 <= days <= 365
      days
    end
  end
end
