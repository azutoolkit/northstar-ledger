require "../proposals/reopening"

module Northstar
  # Reverses the entry of a vendor bill.
  class Entries::ReverseService
    include CommandService
    include Proposals::Reopening

    def call(entry_id : String) : Entries::ReverseResponse
      entry = @books.entry(entry_id) || Northstar.refuse("not_found", "This entry does not exist.")
      reversal = reverse_bill(entry)
      @books.proposal_of_bill(entry.source.id).try { |proposal| reopen(proposal) }
      Entries::ReverseResponse.new(reversal: reversal)
    end
  end
end
