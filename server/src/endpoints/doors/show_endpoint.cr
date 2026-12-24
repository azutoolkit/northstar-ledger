module Northstar
  struct Doors::ShowEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Doors::ShowResponse))
    public!
    summary "Whether anybody can try a sample company here"
    get "/v1/door"

    class_property? sample : Bool = false

    def call : Azu::Response::Json(Doors::ShowResponse)
      Azu::Response::Json(Doors::ShowResponse).new(Doors::ShowResponse.new(sample: Doors::ShowEndpoint.sample?))
    end
  end
end
