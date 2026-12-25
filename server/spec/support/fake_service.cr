require "http/server"
require "json"

module Northstar::Specs
  # Stands in for a service on a local port. It answers what an example tells it to, and keeps what it was asked.
  abstract class FakeService
    record Asked, method : String, path : String, query : URI::Params, headers : HTTP::Headers, body : String do
      def json : JSON::Any
        JSON.parse(body)
      end
    end

    getter asked = [] of Asked
    getter url : String
    # How many requests to answer with an outage first.
    property failures = 0
    # Runs after a request was taken and before it is answered: what happens meanwhile.
    property meanwhile : Proc(Asked, Nil)?

    # What the next answer says besides.
    getter headers = {} of String => String

    def initialize
      @server = HTTP::Server.new { |context| handle(context) }
      @url = "http://#{@server.bind_tcp("127.0.0.1", 0)}"
      spawn { @server.listen }
    end

    def asked_for(path : String) : Array(Asked)
      asked.select(&.path.==(path))
    end

    # What it answers: a status and something that becomes JSON.
    abstract def answer(asked : Asked) : {Int32, JSON::Any}

    private def handle(context : HTTP::Server::Context) : Nil
      request = context.request
      found = Asked.new(request.method, request.path, request.query_params, request.headers, request.body.try(&.gets_to_end) || "")
      @asked << found
      meanwhile.try(&.call(found))
      context.response.content_type = "application/json"
      if @failures > 0
        @failures -= 1
        context.response.status_code = 503
        return
      end
      context.response.status_code, body = answer(found)
      headers.each { |name, value| context.response.headers[name] = value }
      headers.clear
      context.response.print(body.to_json) unless context.response.status_code == 204
    end

    private def say(status : Int32, body) : {Int32, JSON::Any}
      {status, JSON.parse(body.to_json)}
    end

    # The keys of the request, without the word before them.
    private def bearer(asked : Asked) : String
      asked.headers["Authorization"]?.to_s.split(' ').last
    end
  end
end
