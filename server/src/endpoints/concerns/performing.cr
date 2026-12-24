module Northstar
  module Performing
    KEY = /\A[A-Za-z0-9_-]{8,128}\z/

    private def perform(request, as type : T.class, & : Books, String, Time -> T) : Azu::Response::Json(T) forall T
      member = principal!.as(Member)
      description = description_of(request)
      Northstar.refuse("invalid_input", "A text cannot contain a null character.") if null_in?(description) || context.request.path.includes?("%00")
      outcome = Commands::OnceService.new(member.org_id, member.id).call(idempotency_key, description, T) do |books|
        # Asked again under the lock: they may have been removed, or made a viewer, while this waited its turn.
        still = books.people.any? { |person| person.id == member.id && person.approver? }
        Northstar.refuse("not_allowed", "You can no longer change these books.") unless still
        yield books, member.id, books.now
      end
      Azu::Response::Json(T).new(outcome)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end

    private def idempotency_key : String
      key = context.request.headers["Idempotency-Key"]?
      return key if key && KEY.matches?(key) && !key.starts_with?(Commands::OnceService::AUTOMATIC)
      raise RefusalResponse.of(HTTP::Status::BAD_REQUEST, "idempotency_key_required", "Send an Idempotency-Key header of 8 to 128 letters, digits, _ or -, not starting with auto-.")
    end

    private def description_of(request) : JSON::Any
      JSON::Any.new({
        "do"   => JSON::Any.new("#{context.request.method} #{context.request.path}"),
        "with" => JSON.parse(request.to_json),
      })
    end

    # PostgreSQL keeps none, so it would fail somewhere further on.
    private def null_in?(value : JSON::Any) : Bool
      case raw = value.raw
      when String then raw.includes?('\0')
      when Array  then raw.any? { |item| null_in?(item) }
      when Hash   then raw.any? { |_, item| null_in?(item) }
      else             false
      end
    end
  end
end
