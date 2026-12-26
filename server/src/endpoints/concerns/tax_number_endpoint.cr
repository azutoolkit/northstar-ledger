require "./account_endpoint"

module Northstar
  # For a vendor's tax number. Not a command: a command is remembered with what it was sent.
  module TaxNumberEndpoint
    # Enough to enter those of every vendor in January.
    TRIES = 200

    macro included
      include AccountEndpoint
      humans_only!
      require_role :bookkeeper
    end

    private def changing(& : Member -> VendorTaxNumbers::ChangeResponse) : Azu::Response::Json(VendorTaxNumbers::ChangeResponse)
      answering do
        member = principal!.as(Member)
        Attempts.count("vendor-tax", "#{member.org_id}/#{member.id}", TRIES)
        Azu::Response::Json(VendorTaxNumbers::ChangeResponse).new(yield member)
      end
    end
  end
end
