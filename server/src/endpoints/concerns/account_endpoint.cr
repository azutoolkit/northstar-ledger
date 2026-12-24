module Northstar
  # What the endpoints around signing in share. None of it is remembered under a key: a second try is a new one.
  module AccountEndpoint
    macro included
      max_body_size 16_384
    end

    private def answering(&)
      header "Cache-Control", "no-store"
      yield
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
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
end
