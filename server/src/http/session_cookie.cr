require "../db/access"

module Northstar::Http
  # Where the browser keeps its session. Scripts cannot read it, and other sites cannot send it with a form.
  module SessionCookie
    extend self

    # Who the page believes it is acting for.
    PERSON_HEADER = "X-Northstar-Person"

    # Browsers take a `__Host-` cookie only over HTTPS and only from this host.
    def name : String
      Azu.strict_environment? ? "__Host-northstar" : "northstar"
    end

    def read(request : HTTP::Request) : Member?
      token = request.cookies[name]?.try(&.value).presence
      return unless token && token.bytesize <= 128
      Access.member(token, request.headers[PERSON_HEADER]?.presence)
    end

    def write(response : HTTP::Server::Response, token : String) : Nil
      response.cookies << cookie(name, token, Access::LIFETIME)
    end

    def clear(response : HTTP::Server::Response) : Nil
      response.cookies << cookie(name, "", Time::Span.zero)
    end

    def cookie(name : String, value : String, max_age : Time::Span) : HTTP::Cookie
      HTTP::Cookie.new(name, value, path: "/", max_age: max_age, secure: Azu.strict_environment?, http_only: true, samesite: HTTP::Cookie::SameSite::Lax)
    end
  end
end
