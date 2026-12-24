require "digest/sha256"
require "./keeping"

module Northstar
  # Sends somebody to a service to allow access. Only they can bring back the answer, once, within ten minutes: so nobody
  # can put an account of their own into somebody else's books.
  class Connections::BeginService
    include Connections::Keeping

    LASTING = 10.minutes

    def self.digest(state : String) : String
      Digest::SHA256.hexdigest(state)
    end

    def call(service : String) : String
      check_now
      Northstar.refuse("not_found", "This service is connected in another way.") unless service == "square"
      state = Random::Secure.urlsafe_base64(32)
      address = asking(service) { Square.address(state) }
      DATABASE.insert.into(:connection_attempts).values(
        digest: BeginService.digest(state), org_id: @member.org_id, person_id: @member.id, service: service, expires_at: Azu::Clock.now + LASTING,
      ).commit
      address
    end
  end
end
