require "../db/sample_company"
require "./requests"
require "./session_endpoints"

module Northstar::Http
  # Lets a visitor into a new sample company, where they play everybody. Real books never have such a door: it is
  # mounted only when `NORTHSTAR_SAMPLE` is on, and a production environment refuses to start with it.
  struct StartSampleEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Empty)
    include AccountEndpoint
    public!
    summary "Create a sample company and sign in to it as its owner"
    success_status 204

    # Each one adds hundreds of rows, so an address gets only so many.
    def call : Azu::Response::Empty
      answering do
        Attempts.count("address", address, Accounts.tries_per_address)
        SessionCookie.write(context.response, start)
        nothing
      end
    end

    private def start : String
      snapshot = Snapshot.from_json(SampleCompany::BOOKS)
      org_id = SampleCompany.create(snapshot)
      owner = snapshot.people.find!(&.owner?)
      Access.issue(org_id, owner.id)
    end
  end
end
