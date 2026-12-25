module Northstar
  struct Accounts::CreateRequest
    include Azu::Request
    getter code : String
    getter name : String
    getter purpose : String?

    # Said here, because a wrong one is no account at all.
    def known_purpose : AccountPurpose?
      purpose.try { |text| AccountPurpose.parse?(text) || Northstar.refuse("invalid_input", "An account can be LASTING or a LOAN.") }
    end
  end
end
