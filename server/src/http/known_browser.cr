require "../db/sealed"
require "./session_cookie"

module Northstar::Http
  # Remembers that somebody signed in with this browser before. It opens nothing: whoever guesses at an email from
  # elsewhere just cannot use up the tries of the people it belongs to.
  module KnownBrowser
    extend self

    LIFETIME = 365.days

    def name : String
      "#{SessionCookie.name}-known"
    end

    # Which browser this is, if this person signed in with it.
    def read(request : HTTP::Request, email : String) : String?
      sealed = request.cookies[name]?.try(&.value).presence
      Sealed.open(sealed, purpose(email)) if sealed && sealed.bytesize <= 256
    rescue Sealed::Broken | Base64::Error
    end

    def write(response : HTTP::Server::Response, email : String) : Nil
      response.cookies << SessionCookie.cookie(name, Sealed.seal(Random::Secure.hex(16), purpose(email)), LIFETIME)
    end

    private def purpose(email : String) : String
      "browser/#{Accounts.plain(email)}"
    end
  end
end
