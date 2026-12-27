module Northstar
  # Everybody who did something here.
  class Books
    def people : Array(Person)
      Records::Person.of(org_id).order(position: :asc).all(as: Person)
    end

    def owner?(person_id : String) : Bool
      people.any? { |person| person.id == person_id && person.owner? }
    end

    # The person work without a person is done as.
    def agent(id : String) : Person
      Records::Person.of(org_id).where(id: id, kind: "agent").first(as: Person) || raise "#{organization.name} has no agent #{id}"
    end
  end
end
