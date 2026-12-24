require "../db/accounts"
require "./command_endpoint"
require "./session_cookie"
require "./known_browser"

module Northstar
  # Who is signed in, and what time it is in their books.
  value SessionShown, person : Person, company : String, sample : Bool, two_step : Bool, now : Time

  value NewSecret, secret : String, address : String
  value RecoveryCodes, codes : Array(String)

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

    # One subscriber holds a whole IPv6 network, so that counts as one address.
    private def address : String
      address = Azu::Handler::ClientAddress.of(context.request) || return "unknown"
      Azu::Handler::ClientAddress.parse(address).try { |parsed| Azu::Handler::ClientAddress.key(parsed) } || address
    end

    # The larger IPv6 network it is part of. A subscriber may hold that whole, too.
    private def network : String?
      address = Azu::Handler::ClientAddress.of(context.request).try { |found| Azu::Handler::ClientAddress.parse(found) }
      Azu::Handler::ClientAddress.key(address, 48) if address && !Azu::Handler::ClientAddress.ipv4?(address)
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
        browser = KnownBrowser.read(context.request, input.email)
        SessionCookie.write(context.response, Accounts.sign_in(input.email, input.password, input.code, address, network, browser))
        KnownBrowser.write(context.response, input.email) unless browser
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
        email = email_request.email
        Accounts.forgot(email, address, network, KnownBrowser.read(context.request, email))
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
        email = Accounts.look_at(input.token, address).email
        token = Accounts.use_link(input.token, input.password)
        if token
          SessionCookie.write(context.response, token)
          KnownBrowser.write(context.response, email)
        end
        Azu::Response::Json(LinkUsed).new(LinkUsed.new(signed_in: !token.nil?))
      end
    end
  end

  # --- One's own account

  struct ChangePasswordRequest
    include Azu::Request
    getter password : String
    @[JSON::Field(key: "newPassword")]
    getter new_password : String
    validate password, presence: true, size: 1..200
    validate new_password, presence: true, size: 1..200
  end

  struct ChangePasswordEndpoint
    include Azu::Endpoint(ChangePasswordRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Change one's own password, which ends every other session"
    post "/v1/password"

    def call : Azu::Response::Empty
      answering do
        input = change_password_request
        Accounts.change_password(principal!.as(Member), input.password, input.new_password)
        nothing
      end
    end
  end

  struct NewSecretEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(NewSecret))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "A secret for an authenticator app. Nothing changes until a code proves the app has it"
    post "/v1/two-step/secret"

    def call : Azu::Response::Json(NewSecret)
      answering do
        member = principal!.as(Member)
        secret = OneTimeCodes.new_secret
        email = Access.person(member.org_id, member.id).try(&.email) || member.id
        Azu::Response::Json(NewSecret).new(NewSecret.new(secret: secret, address: OneTimeCodes.address(secret, email)))
      end
    end
  end

  struct TurnOnTwoStepRequest
    include Azu::Request
    getter password : String
    getter secret : String
    getter code : String
    validate password, presence: true, size: 1..200
    validate secret, presence: true, size: 1..64
    validate code, presence: true, size: 1..16
  end

  struct TurnOnTwoStepEndpoint
    include Azu::Endpoint(TurnOnTwoStepRequest, Azu::Response::Json(RecoveryCodes))
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Ask for a code at every sign-in from now on. Answers recovery codes, once"
    post "/v1/two-step"

    def call : Azu::Response::Json(RecoveryCodes)
      answering do
        input = turn_on_two_step_request
        codes = Accounts.turn_on(principal!.as(Member), input.password, input.secret, input.code)
        Azu::Response::Json(RecoveryCodes).new(RecoveryCodes.new(codes: codes))
      end
    end
  end

  struct PasswordRequest
    include Azu::Request
    getter password : String
    validate password, presence: true, size: 1..200
  end

  struct TurnOffTwoStepEndpoint
    include Azu::Endpoint(PasswordRequest, Azu::Response::Empty)
    include AccountEndpoint
    humans_only!
    require_role :viewer
    summary "Stop asking for codes"
    post "/v1/two-step/off"

    def call : Azu::Response::Empty
      answering do
        Accounts.turn_off(principal!.as(Member), password_request.password)
        nothing
      end
    end
  end
end
