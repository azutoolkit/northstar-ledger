require "digest/sha256"
require "./keeping"

module Northstar
  # Sends somebody to a service to allow access. Only they can bring back the answer, once, before the time is over: so
  # nobody can put an account of their own into somebody else's books.
  class Connections::BeginService
    include Connections::Keeping

    LASTING = 10.minutes
    # Banks ask for codes and approvals.
    LASTING_AT_BANK = 30.minutes

    def self.digest(state : String) : String
      Digest::SHA256.hexdigest(state)
    end

    # What the server keeps of a way to a bank and back.
    def self.purpose(digest : String) : String
      "visit #{digest}"
    end

    def call(service : String) : String
      check_now
      state = Random::Secure.urlsafe_base64(32)
      case service
      when "square"
        address, lasting = asking(service) { Square.address(state) }, LASTING
      when "quickbooks", "xero"
        Books.view(@member.org_id) { |books| check_alone(books, service) }
        address, lasting = asking(service) { service == "xero" ? Xero.address(state) : QuickBooks.address(state) }, LASTING
      when "plaid"
        address, visit = asking(service) { visit("#{Letters.address}/connect?state=#{state}") }
        lasting = LASTING_AT_BANK
      else
        Northstar.refuse("not_found", "This service is connected in another way.")
      end
      digest = BeginService.digest(state)
      DATABASE.insert.into(:connection_attempts).values(
        digest: digest, org_id: @member.org_id, person_id: @member.id, service: service, expires_at: Azu::Clock.now + lasting,
        visit: visit.try { |kept| Sealed.seal(kept.to_json, BeginService.purpose(digest)) },
      ).commit
      address
    end

    # Whoever is locked out signs in again. Only when that access is over for good, it takes a new one.
    private def visit(back : String) : {String, Plaid::Visit}
      broken = Books.view(@member.org_id) do |books|
        check_alone(books, "plaid")
        found = books.connection("plaid")
        Northstar.refuse("wrong_state", "Your bank is connected already. Disconnect it first.") if found && !found.status.disconnected? && !found.status.broken?
        found if found && found.status.broken?
      end
      who = "company-#{@member.org_id}"
      begin
        return Plaid.visit(who, back, LASTING_AT_BANK, keys: Connections.plaid_keys(@member.org_id, broken)) if broken
      rescue Provider::Locked
        # Falls through to a new one.
      end
      Plaid.visit(who, back, LASTING_AT_BANK)
    end
  end
end
