require "base64"
require "digest/sha256"

module Northstar
  struct Logos::UpdateEndpoint
    include Azu::Endpoint(Logos::UpdateRequest, Azu::Response::Json(Letterheads::UpdateResponse))
    include CommandEndpoint
    max_body_size 262_144
    summary "Change the picture on invoices, or take it away"
    put "/v1/logo"

    def call : Azu::Response::Json(Letterheads::UpdateResponse)
      picture = Base64.decode(update_request.logo)
      # The command is kept for good, and its digest is enough to tell a repeat.
      perform({digest: Digest::SHA256.hexdigest(picture)}, Letterheads::UpdateResponse) { |books, actor, now| Logos::UpdateService.new(books, actor, now).call(picture) }
    rescue Base64::Error
      raise RefusalResponse.of(HTTP::Status::UNPROCESSABLE_ENTITY, "invalid_input", "This is not a picture that can be used.")
    end
  end
end
