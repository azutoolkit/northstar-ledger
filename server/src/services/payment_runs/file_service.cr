require "./changing"

module Northstar
  # The file somebody brings to the bank. It was written when the payment was released, so it is the same however often it is asked for.
  class PaymentRuns::FileService
    include PaymentRuns::Changing

    def initialize(@books : Books)
    end

    def call(id : String) : {Int32, String}
      run = @books.payment_run(id) || Northstar.refuse("not_found", "This payment does not exist.")
      Northstar.refuse("wrong_state", "There is no file for this payment.") unless run.way.file? && run.status.released?
      check_accounts(run)
      {run.number, @books.payment_file(run) || Northstar.refuse("wrong_state", "There is no file for this payment.")}
    end
  end
end
