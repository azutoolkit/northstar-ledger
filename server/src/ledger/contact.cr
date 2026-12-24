require "./names"
require "./refusal"

module Northstar
  # How somebody is reached. The interface has the same rule for an address in `src/ledger/letterhead.ts`.
  module Contact
    extend self

    EMAIL = /\A[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+\z/

    def email?(text : String) : Bool
      text.size <= 254 && EMAIL.matches?(text)
    end

    ADDRESS = {6, 300}

    # An address of a few lines, or nil when there is none.
    def address(text : String?) : String?
      address = Names.lines(text || "", *ADDRESS)
      Northstar.refuse("invalid_input", "An address has up to #{ADDRESS[0]} lines and #{ADDRESS[1]} characters.") unless address
      address.presence
    end
  end
end
