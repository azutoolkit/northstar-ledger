module Northstar
  # What every change to what was paid of a bill needs.
  module Bills::Changing
    private def open_bill(id : String, revision : Int32) : Bill
      bill = @books.bill(id) || Northstar.refuse("not_found", "This bill does not exist.")
      Northstar.refuse("stale", "This bill changed while you were looking. Review it again.") if bill.revision != revision
      Northstar.refuse("wrong_state", "This bill was taken back.") if bill.voided
      bill
    end

    private def store(bill : Bill, paid : Cents) : Bill
      changed = bill.copy_with(paid: paid, revision: bill.revision + 1)
      @books.save_bill(changed)
      changed
    end
  end
end
