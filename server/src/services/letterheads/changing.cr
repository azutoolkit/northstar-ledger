module Northstar
  # What a change to how invoices look needs, the logo included.
  module Letterheads::Changing
    # They say where money goes, so only an owner may change them.
    private def check_owner : Nil
      Northstar.refuse("not_allowed", "Only an owner can change this.") unless @books.owner?(@actor_id)
    end

    private def save(letterhead : Letterhead) : Letterheads::UpdateResponse
      @books.change_letterhead(letterhead)
      Letterheads::UpdateResponse.new(letterhead: letterhead)
    end
  end
end
