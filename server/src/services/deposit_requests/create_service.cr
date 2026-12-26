module Northstar
  # Asks a customer to pay ahead. The same as `src/ledger/deposit-requests.ts` in the interface.
  class DepositRequests::CreateService
    include CommandService

    FIRST_NUMBER        = 101
    LONGEST_DESCRIPTION = 200

    # Whoever makes a request chooses its id, so asking twice makes one.
    def call(id : String, customer_id : String, amount : Cents, description : String, due_date : Day) : DepositRequests::ChangeResponse
      Northstar.refuse("invalid_input", "This is not an id for a deposit request.") unless Invoices::Drafting::ID.matches?(id)
      Northstar.refuse("wrong_state", "This deposit request exists already.") if @books.deposit_request(id)
      Northstar.refuse("invalid_input", "Choose a customer.") unless @books.customer(customer_id)
      Northstar.refuse("invalid_input", "The amount must be above zero.") unless amount.in?(1..Money::MAX)
      about = Names.line(description, LONGEST_DESCRIPTION) || Northstar.refuse("invalid_input", "Say in up to #{LONGEST_DESCRIPTION} characters what the deposit is for.")
      on = Dates.of(@now)
      Northstar.refuse("invalid_input", "The day to pay by has passed.") if due_date < on
      request = DepositRequest.new(
        id: id, number: {@books.last_request_number + 1, FIRST_NUMBER}.max, customer_id: customer_id, on: on, due_date: due_date, amount: amount,
        description: about, prepared_by: @actor_id, withdrawn: false, revision: 1,
      )
      @books.add_deposit_request(request)
      DepositRequests::ChangeResponse.new(did: "request_deposit", request: request)
    end
  end
end
