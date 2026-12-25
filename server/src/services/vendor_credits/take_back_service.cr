require "./changing"

module Northstar
  # Takes a credit off a bill again.
  class VendorCredits::TakeBackService
    include CommandService
    include VendorCredits::Changing

    def call(id : String, revision : Int32, use_id : String) : VendorCredits::ChangeResponse
      credit = credit(id, revision)
      use = credit.uses.find(&.id.==(use_id))
      bill = use.try { |found| @books.bill(found.bill_id) }
      Northstar.refuse("not_found", "This credit is not used there.") unless use && bill
      @books.take_back_credit_use(use.id, Dates.of(@now))
      finish("take_back_credit_use", credit.copy_with(uses: credit.uses.reject(&.id.==(use.id))), bill, -use.amount)
    end
  end
end
