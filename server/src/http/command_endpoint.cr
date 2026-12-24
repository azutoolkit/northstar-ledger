require "../ledger/commands"

module Northstar::Http
  # What every endpoint that changes the books shares: only people who keep the books may call it, the caller's session says who they are
  # and whose books these are, and the request carries a key that makes repeating it safe.
  module CommandEndpoint
    macro included
      include Performing
      humans_only!
      require_role :bookkeeper
      max_body_size 65_536
    end
  end

  # The same, for what only an owner may do.
  module OwnerCommandEndpoint
    macro included
      include Performing
      humans_only!
      require_role :owner
      max_body_size 65_536
    end
  end

  module Performing
    KEY = /\A[A-Za-z0-9_-]{8,128}\z/

    private def perform(request, as type : T.class, & : Books, String, Time -> T) : Azu::Response::Json(T) forall T
      member = principal!.as(Member)
      description = description_of(request)
      Northstar.refuse("invalid_input", "A text cannot contain a null character.") if null_in?(description) || context.request.path.includes?("%00")
      outcome = Commands.once(member.org_id, member.id, idempotency_key, description, T) do |books|
        # Asked again under the lock: they may have been removed, or made a viewer, while this waited its turn.
        still = books.people.any? { |person| person.id == member.id && person.approver? }
        Northstar.refuse("not_allowed", "You can no longer change these books.") unless still
        yield books, member.id, books.now
      end
      Azu::Response::Json(T).new(outcome)
    rescue ex : Refusal
      raise Http.error(ex)
    end

    private def idempotency_key : String
      key = context.request.headers["Idempotency-Key"]?
      return key if key && KEY.matches?(key) && !key.starts_with?(Commands::AUTOMATIC)
      raise Http.error(HTTP::Status::BAD_REQUEST, "idempotency_key_required", "Send an Idempotency-Key header of 8 to 128 letters, digits, _ or -, not starting with auto-.")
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

  STATUS = {
    "not_found"       => HTTP::Status::NOT_FOUND,
    "stale"           => HTTP::Status::CONFLICT,
    "already_decided" => HTTP::Status::CONFLICT,
    "already_posted"  => HTTP::Status::CONFLICT,
    "key_reused"      => HTTP::Status::CONFLICT,
    "books_disagree"  => HTTP::Status::CONFLICT,
    "not_allowed"     => HTTP::Status::FORBIDDEN,
    "not_right"       => HTTP::Status::UNAUTHORIZED,
    "code_required"   => HTTP::Status::UNAUTHORIZED,
    "wrong_code"      => HTTP::Status::UNAUTHORIZED,
    "link_gone"       => HTTP::Status::GONE,
  }

  def self.error(refusal : Refusal) : Azu::Response::Error
    error(STATUS.fetch(refusal.code, HTTP::Status::UNPROCESSABLE_ENTITY), refusal.code, refusal.message.to_s)
  end

  def self.error(status : HTTP::Status, code : String, message : String) : Azu::Response::Error
    Azu::Response::Error.new(message, status, code: code)
  end
end
