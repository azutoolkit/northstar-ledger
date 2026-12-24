module Northstar
  # An owner also decides on people, limits and closing. A viewer changes nothing.
  enum AccessLevel
    OWNER
    BOOKKEEPER
    VIEWER
  end
end
