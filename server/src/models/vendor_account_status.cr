module Northstar
  enum VendorAccountStatus
    # Somebody still has to ask the vendor whether it is theirs.
    WAITING
    CONFIRMED
    # Another one took its place, or somebody removed it.
    REPLACED
  end
end
