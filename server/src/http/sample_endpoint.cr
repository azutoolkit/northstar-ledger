require "../db/sample_company"
require "./requests"

module Northstar::Http
  # Hands out access to a new sample company. Real books never have such a door: it is mounted only when
  # `NORTHSTAR_SAMPLE` is on, and a production environment refuses to start with it.
  struct StartSampleEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Hash(String, String)))
    public!
    summary "Create a sample company, and a token for each person in it"
    success_status 201

    def call : Azu::Response::Json(Hash(String, String))
      snapshot = Snapshot.from_json(SampleCompany::BOOKS)
      org_id = SampleCompany.create(snapshot)
      people = snapshot.people.select { |person| person.kind == "human" }
      header "Cache-Control", "no-store"
      status 201
      Azu::Response::Json(Hash(String, String)).new(people.to_h { |person| {person.id, Access.issue(org_id, person.id)} })
    end
  end
end
