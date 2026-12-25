require "./performing"

module Northstar
  # For what a stolen session must not be enough for: whoever uses an authenticator app gives a code. It comes in a header,
  # because a command is remembered with what it was sent.
  module SecondStep
    CODE = "X-Northstar-Code"

    macro included
      include Performing
    end

    private def perform_with_code(request, as type : T.class, & : Books, String, Time -> T) : Azu::Response::Json(T) forall T
      checking = second_step
      code = context.request.headers[CODE]?
      counting { checking.try(&.count(code)) }
      is_right = false
      answer = perform(request, type) do |books, actor, now|
        # Spent only if the rest goes through.
        done = yield books, actor, now
        checking.try(&.check(code))
        is_right = true
        done
      end
      # A repeated command answers without looking at the code, so that says nothing about it.
      checking.try(&.forget) if is_right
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
