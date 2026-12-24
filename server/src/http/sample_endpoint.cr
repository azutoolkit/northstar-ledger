require "../db/sample_company"
require "./requests"
require "./session_cookie"

module Northstar::Http
  # Lets a visitor into a new sample company, where they play everybody. Real books never have such a door: it is
  # mounted only when `NORTHSTAR_SAMPLE` is on, and a production environment refuses to start with it.
  struct StartSampleEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Empty)
    public!
    summary "Create a sample company and sign in to it as its owner"
    success_status 204

    def call : Azu::Response::Empty
      snapshot = Snapshot.from_json(SampleCompany::BOOKS)
      org_id = SampleCompany.create(snapshot)
      owner = snapshot.people.find!(&.owner?)
      header "Cache-Control", "no-store"
      SessionCookie.write(context.response, Access.issue(org_id, owner.id))
      status 204
      Azu::Response::Empty.new
    end
  end
end
