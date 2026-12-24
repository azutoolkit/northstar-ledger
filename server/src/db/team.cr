require "./accounts"
require "./companies"

module Northstar
  # `joined` once they have chosen a password.
  value TeamMember, person : Person, joined : Bool

  value PersonRemoved, kind : String = "person_removed", id : String

  # The people of a company, for its owners.
  class Team
    INVITATIONS = 20

    def initialize(@books : Books, @actor_id : String)
    end

    def members : Array(TeamMember)
      @books.people.compact_map do |person|
        TeamMember.new(person: person, joined: !login(person).nil?) if person.kind == "human" && person.left_at.nil?
      end
    end

    def invite(name : String, email : String, access : AccessLevel) : TeamMember
      check_owner
      id = Companies.add_person(@books.org_id, name, email, access)
      Accounts.send_link(@books.org_id, id)
      TeamMember.new(person: person(id), joined: false)
    end

    def invite_again(id : String) : TeamMember
      check_owner
      person = person(id)
      Northstar.refuse("wrong_state", "#{person.name} has joined already.") if login(person)
      Accounts.send_link(@books.org_id, id)
      TeamMember.new(person: person, joined: false)
    end

    def change(id : String, access : AccessLevel) : TeamMember
      check_owner
      person = person(id)
      check_somebody_stays(person) unless access.owner?
      DATABASE.update.table(:people).set(access: access.to_s, role: access.to_s.capitalize).where(org_id: @books.org_id, id: id).commit
      take_back_approvals(id) if access.viewer?
      TeamMember.new(person: person(id), joined: !login(person).nil?)
    end

    # They are out at once. What they did stays, with their name.
    def remove(id : String) : Nil
      check_owner
      person = person(id)
      check_somebody_stays(person)
      DATABASE.update.table(:people).set(left_at: @books.now).where(org_id: @books.org_id, id: id).commit
      DATABASE.delete.from(:links).where(org_id: @books.org_id, person_id: id).commit
      take_back_approvals(id)
      Access.end_all(@books.org_id, id)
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

    # Each one sends mail to an address the owner types. Counted before the company is locked: a count inside would be
    # undone along with a refused invitation, and trying would be free.
    def self.count_invitation(org_id : Int64) : Nil
      Attempts.count("invite", org_id.to_s, INVITATIONS)
    rescue ex : Attempts::TooMany
      Northstar.refuse("too_many_attempts", ex.message.to_s)
    end

    # Asked again here, under the lock: an owner may have been made a viewer a moment ago. Invitations send mail, so a
    # sample company, which anybody can open, has none.
    private def check_owner : Nil
      Northstar.refuse("not_allowed", "Only an owner can change who is here.") unless @books.owner?(@actor_id)
      Northstar.refuse("wrong_state", "The people of a sample company stay as they are.") if @books.organization.fixed_now
    end

    # Somebody has to be left who can let others in. Whoever was only invited may never come.
    private def check_somebody_stays(person : Person) : Nil
      return unless person.owner?
      return if @books.people.any? { |other| other.owner? && other.id != person.id && login(other) }
      Northstar.refuse("wrong_state", "#{person.name} is the only owner. Make somebody else an owner first.")
    end

    private def person(id : String) : Person
      person = Access.person(@books.org_id, id)
      Northstar.refuse("not_found", "This person is not here.") unless person && person.kind == "human"
      person
    end

    private def login(person : Person) : LoginRow?
      Accounts.login(@books.org_id, person.id)
    end
  end
end
