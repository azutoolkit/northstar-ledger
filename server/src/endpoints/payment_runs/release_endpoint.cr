module Northstar
  struct PaymentRuns::ReleaseEndpoint
    include Azu::Endpoint(RevisionRequest, Azu::Response::Json(PaymentRuns::ChangeResponse))
    include CommandEndpoint
    summary "Agree to a payment, or release it"
    post "/v1/payment-runs/:id/release"

    # A command is remembered with what it was sent, and a code must not be.
    CODE = "X-Northstar-Code"

    def call : Azu::Response::Json(PaymentRuns::ChangeResponse)
      input = revision_request
      checking = second_step
      code = context.request.headers[CODE]?
      counting { checking.try(&.count(code)) }
      answer = perform(input, PaymentRuns::ChangeResponse) do |books, actor, now|
        # Spent only if the release goes through.
        released = PaymentRuns::ReleaseService.new(books, actor, now).call(params["id"], input.revision)
        checking.try(&.check(code))
        released
      end
      checking.try(&.forget)
      answer
    end

    # Nobody signs in to a sample.
    private def second_step : TwoSteps::CheckService?
      member = principal!.as(Member)
      Accounts.login(member.org_id, member.id).try { |login| TwoSteps::CheckService.new(login) }
    end

    private def counting(&) : Nil
      yield
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    rescue ex : Attempts::TooMany
      raise Azu::Response::RateLimitError.new(retry_after: ex.wait, message: ex.message, code: "too_many_attempts")
    end
  end
end
