require "./standing"

module Northstar
  # The opening balances, or the months the books may start with.
  class Openings::ShowService
    include CommandService
    include Openings::Standing

    def call : OpeningState
      state
    end
  end
end
