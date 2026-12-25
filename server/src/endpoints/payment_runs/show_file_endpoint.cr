module Northstar
  struct PaymentRuns::ShowFileEndpoint
    include Azu::Endpoint(NoInput, FileResponse)
    include AccountEndpoint
    humans_only!
    require_role :bookkeeper
    summary "The file of a released payment, for the company's bank"
    get "/v1/payment-runs/:id/file"

    # It holds the account numbers of up to a hundred vendors.
    TRIES = 60

    def call : FileResponse
      answering do
        member = principal!.as(Member)
        Attempts.count("payment-file", "#{member.org_id}/#{member.id}", TRIES)
        number, file = Books.view(member.org_id) { |books| PaymentRuns::FileService.new(books).call(params["id"]) }
        content_type "text/plain; charset=us-ascii"
        header "Cache-Control", "private, no-store"
        header "X-Content-Type-Options", "nosniff"
        header "Content-Disposition", %(attachment; filename="payment-#{number}.txt")
        FileResponse.new(file.to_slice)
      end
    end
  end
end
