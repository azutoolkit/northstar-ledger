require "./account_endpoint"

module Northstar
  # For where a vendor is paid. Like connections, these are not commands: a command is remembered with what it was sent.
  module VendorAccountEndpoint
    # Vendors change their bank rarely.
    TRIES = 60

    macro included
      include AccountEndpoint
      humans_only!
      require_role :bookkeeper
    end

    private def changing(& : Member -> VendorAccounts::ChangeResponse) : Azu::Response::Json(VendorAccounts::ChangeResponse)
      answering do
        member = principal!.as(Member)
        Attempts.count("vendor-accounts", "#{member.org_id}/#{member.id}", TRIES)
        Azu::Response::Json(VendorAccounts::ChangeResponse).new(yield member)
      end
    end
  end
end
