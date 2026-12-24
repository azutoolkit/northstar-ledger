module Northstar
  # Whom a link is for.
  class Links::ShowService
    def call(token : String, address : String) : Links::ShowResponse
      Attempts.count("address", address, Accounts.tries_per_address)
      link = Links.find(token)
      person = link.try { |found| Access.person(found.org_id, found.person_id) }
      email = person.try(&.email)
      Northstar.refuse("link_gone", Links::GONE) unless link && person && email
      Links::ShowResponse.new(kind: link.kind, name: person.name, email: email, company: company(link.org_id))
    end

    private def company(org_id : Int64) : String
      DATABASE.query.from(:organizations).select(:name).where(id: org_id).first!(as: String)
    end
  end
end
