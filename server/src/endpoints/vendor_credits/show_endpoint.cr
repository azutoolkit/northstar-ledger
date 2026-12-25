module Northstar
  struct VendorCredits::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "One credit from a vendor, with everything that belongs to it"
    get "/v1/vendor-credits/:id"

    def call : Azu::Response::Json(Slice)
      read { |org_id| Books::SnapshotReader.one(org_id, Books::Selection::List::VendorCredits, params["id"]) }
    end
  end
end
