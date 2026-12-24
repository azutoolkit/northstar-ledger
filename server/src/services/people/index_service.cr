require "./changing"

module Northstar
  # The people of a company, for its owners.
  class People::IndexService
    include CommandService
    include People::Changing

    def call : Array(TeamMember)
      @books.people.compact_map do |person|
        TeamMember.new(person: person, joined: !login(person).nil?) if person.kind == "human" && person.left_at.nil?
      end
    end
  end
end
