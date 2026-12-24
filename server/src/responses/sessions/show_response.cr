module Northstar
  # Who is signed in, and what time it is in their books.
  value Sessions::ShowResponse, person : Person, company : String, sample : Bool, two_step : Bool, now : Time
end
