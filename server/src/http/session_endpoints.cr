require "../db/accounts"
require "./command_endpoint"
require "./session_cookie"

module Northstar
  # Who is signed in, and what time it is in their books.
  value SessionShown, person : Person, company : String, sample : Bool, two_step : Bool, now : Time

  # Without a session, a code is still needed.
  value LinkUsed, signed_in : Bool

  # What this server offers somebody who has not signed in.
  value DoorShown, sample : Bool
end

module Northstar::Http
  struct SignInRequest
    include Azu::Request
    getter email : String
    getter password : String
    getter code : String?
    validate email, presence: true, size: 3..254
    validate password, presence: true, size: 1..200
  end

  struct EmailRequest
    include Azu::Request
    getter email : String
    validate email, presence: true, size: 3..254
  end

  struct LinkRequest
    include Azu::Request
    getter token : String
    validate token, presence: true, size: 1..128
  end

  struct UseLinkRequest
    include Azu::Request
    getter token : String
    getter password : String
    validate token, presence: true, size: 1..128
    validate password, presence: true, size: 1..200
  end

  # What the endpoints around signing in share. None of it is remembered under a key: a second try is a new one.
  module AccountEndpoint
    macro included
      max_body_size 16_384
    end

    private def answering(&)
      header "Cache-Control", "no-store"
      yield
    rescue ex : Refusal
      raise Http.error(ex)
    rescue ex : Attempts::TooMany
      raise Azu::Response::RateLimitError.new(retry_after: ex.wait, message: ex.message, code: "too_many_attempts")
    end

    private def address : String
      Azu::Handler::ClientAddress.of(context.request) || "unknown"
    end

    private def nothing : Azu::Response::Empty
      status 204
      Azu::Response::Empty.new
    end
  end

  struct ShowDoorEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(DoorShown))
    public!
    summary "Whether anybody can try a sample company here"
    get "/v1/door"

    class_property? sample : Bool = false

    def call : Azu::Response::Json(DoorShown)
      Azu::Response::Json(DoorShown).new(DoorShown.new(sample: ShowDoorEndpoint.sample?))
    end
  end

  struct ShowSessionEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(SessionShown))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Who is signed in"
    get "/v1/session"

    def call : Azu::Response::Json(SessionShown)
      answering do
        member = principal!.as(Member)
        person = Access.person(member.org_id, member.id) || raise "#{member.id} is gone"
        books = Books.view(member.org_id, &.itself)
        two_step = !Accounts.login(member.org_id, member.id).try(&.totp_secret).nil?
        shown = SessionShown.new(person: person, company: books.organization.name, sample: !books.organization.fixed_now.nil?, two_step: two_step, now: books.now)
        Azu::Response::Json(SessionShown).new(shown)
      end
    end
  end

  struct SignInEndpoint
    include Azu::Endpoint(SignInRequest, Azu::Response::Empty)
    include AccountEndpoint
    public!
    summary "Sign in with an email, a password and perhaps a code"
    post "/v1/session"

    def call : Azu::Response::Empty
      answering do
        input = sign_in_request
        SessionCookie.write(context.response, Accounts.sign_in(input.email, input.password, input.code, address))
        nothing
      end
    end
  end

  struct SignOutEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Empty)
    include AccountEndpoint
    require_role :viewer
    summary "End this session"
    delete "/v1/session"

    def call : Azu::Response::Empty
      answering do
        Access.end_session(principal!.as(Member).session)
        SessionCookie.clear(context.response)
        nothing
      end
    end
  end

  struct ForgotPasswordEndpoint
    include Azu::Endpoint(EmailRequest, Azu::Response::Empty)
    include AccountEndpoint
    public!
    summary "Ask for a link to choose a new password. The answer is the same whoever asks"
    post "/v1/password-resets"

    def call : Azu::Response::Empty
      answering do
        Accounts.forgot(email_request.email, address)
        nothing
      end
    end
  end

  struct LookAtLinkEndpoint
    include Azu::Endpoint(LinkRequest, Azu::Response::Json(LinkShown))
    include AccountEndpoint
    public!
    summary "Whom a link is for. It is sent in the body, because addresses end up in logs"
    post "/v1/links/look"

    def call : Azu::Response::Json(LinkShown)
      answering { Azu::Response::Json(LinkShown).new(Accounts.look_at(link_request.token, address)) }
    end
  end

  struct UseLinkEndpoint
    include Azu::Endpoint(UseLinkRequest, Azu::Response::Json(LinkUsed))
    include AccountEndpoint
    public!
    summary "Choose a password with a link, and sign in unless a code is needed too"
    post "/v1/links/use"

    def call : Azu::Response::Json(LinkUsed)
      answering do
        input = use_link_request
        token = Accounts.use_link(input.token, input.password, address)
        SessionCookie.write(context.response, token) if token
        Azu::Response::Json(LinkUsed).new(LinkUsed.new(signed_in: !token.nil?))
      end
    end
  end
end
