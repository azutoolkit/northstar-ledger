module Northstar
  struct PaymentRuns::ConfirmFileEndpoint
    include Azu::Endpoint(PaymentRuns::ConfirmFileRequest, Azu::Response::Json(PaymentRuns::ChangeResponse))
    include CommandEndpoint
    summary "Say that the file was brought to the bank"
    post "/v1/payment-runs/:id/confirm"

    def call : Azu::Response::Json(PaymentRuns::ChangeResponse)
      input = confirm_file_request
      perform(input, PaymentRuns::ChangeResponse) { |books, actor, now| PaymentRuns::ConfirmFileService.new(books, actor, now).call(params["id"], input.revision, input.on) }
    end
  end
end
