require "./finding"

module Northstar
  # Money that comes for it after this is left to a person.
  class DepositRequests::WithdrawService
    include CommandService
    include DepositRequests::Finding

    def call(id : String, revision : Int32) : DepositRequests::ChangeResponse
      request = request(id)
      Northstar.refuse("stale", "This deposit request changed while you were looking. Review it again.") if request.revision != revision
      Northstar.refuse("wrong_state", "This deposit request is not open.") unless request.open?
      withdrawn = request.copy_with(withdrawn: true, revision: request.revision + 1)
      @books.save_deposit_request(withdrawn)
      CheckoutWatching.look_again(@books, withdrawn)
      DepositRequests::ChangeResponse.new(did: "withdraw_deposit_request", request: withdrawn)
    end
  end
end
