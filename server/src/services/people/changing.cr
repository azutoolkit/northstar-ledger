require "../companies/reality"

module Northstar
  # What a change to who is in a company needs.
  module People::Changing
    include Companies::Reality

    # Asked again here, under the lock: an owner may have been made a viewer a moment ago. Invitations send mail, so a
    # sample company, which anybody can open, has none.
    private def check_owner : Nil
      Northstar.refuse("not_allowed", "Only an owner can change who is here.") unless @books.owner?(@actor_id)
      check_real("The people of a sample company stay as they are.")
    end

    private def person(id : String) : Person
      person = Access.person(@books.org_id, id)
      Northstar.refuse("not_found", "This person is not here.") unless person && person.kind == "human"
      person
    end

    private def login(person : Person) : LoginRow?
      Accounts.login(@books.org_id, person.id)
    end

    # Somebody has to be left who can let others in. Whoever was only invited may never come.
    private def check_somebody_stays(person : Person) : Nil
      return unless person.owner?
      return if @books.people.any? { |other| other.owner? && other.id != person.id && login(other) }
      Northstar.refuse("wrong_state", "#{person.name} is the only owner. Make somebody else an owner first.")
    end

    # An approval still waiting for a second one counts only while its giver may approve. So does their word on new bank details.
    private def take_back_approvals(id : String) : Nil
      @books.pending_proposals.each do |proposal|
        approvals = proposal.approvals.reject { |approval| approval.by == id }
        next if approvals.size == proposal.approvals.size && proposal.bank_verified_by != id
        verified_by = proposal.bank_verified_by unless proposal.bank_verified_by == id
        @books.save_proposal(proposal.copy_with(approvals: approvals, bank_verified_by: verified_by, revision: proposal.revision + 1))
      end
    end
  end
end
