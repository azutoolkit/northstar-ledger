module Northstar
  # What everything about one request begins with.
  module DepositRequests::Finding
    private def request(id : String) : DepositRequest
      @books.deposit_request(id) || Northstar.refuse("not_found", "This deposit request does not exist.")
    end
  end
end
