module Northstar
  struct Letterheads::UpdateEndpoint
    include Azu::Endpoint(Letterheads::UpdateRequest, Azu::Response::Json(Letterheads::UpdateResponse))
    include CommandEndpoint
    summary "Change the color, the address and the payment instructions on invoices"
    put "/v1/letterhead"

    def call : Azu::Response::Json(Letterheads::UpdateResponse)
      input = update_request
      perform(input, Letterheads::UpdateResponse) { |books, actor, now| Letterheads::UpdateService.new(books, actor, now).call(input.color, input.address, input.instructions) }
    end
  end
end
