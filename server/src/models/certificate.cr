module Northstar
  # A key somebody is taking to NetSuite, until NetSuite lets us in with it.
  value Certificate, sealed_key : String, certificate : String, ends_at : Time
end
