module Northstar
  # A proposal nobody has decided on.
  module Proposals::Pending
    private def pending(id : String, revision : Int32) : Proposal
      proposal = @books.proposal(id) || Northstar.refuse("not_found", "This proposal no longer exists.")
      Northstar.refuse("already_decided", "Someone already decided this one.") unless proposal.status.pending?
      Northstar.refuse("stale", "This changed while you were looking. Review it again.") if proposal.revision != revision
      proposal
    end
  end
end
