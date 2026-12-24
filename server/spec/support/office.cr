require "../spec_helper"

module Northstar::Specs
  PASSWORD = "a long enough password"

  # A browser at a real company's door, with an address of its own so limits do not add up between examples.
  class Visitor
    getter client = Azu::Testing::Client.new(APP, Northstar.handlers(APP))

    def send(path : String, body = {} of String => String, method : String = "POST", headers = {"X-Requested-With" => "northstar"}) : {Int32, JSON::Any}
      answer(@client.request(method, path, headers: headers, json: body))
    end

    def get(path : String, headers = {} of String => String) : {Int32, JSON::Any}
      answer(@client.get(path, headers: headers))
    end

    def sign_in(email : String, password : String = PASSWORD, code : String? = nil) : {Int32, String?}
      status, body = send("/v1/session", {email: email, password: password, code: code})
      {status, body["error"]?.try(&.["code"].as_s)}
    end

    # A command, under a key of its own.
    def command(path : String, body = {} of String => String, method : String = "POST") : {Int32, JSON::Any}
      send(path, body, method, headers: {"X-Requested-With" => "northstar", "Idempotency-Key" => Random::Secure.hex(8)})
    end

    def cookie : String
      @client.cookies["northstar"]?.to_s
    end

    private def answer(response : Azu::Testing::Response) : {Int32, JSON::Any}
      {response.status_code, response.body.empty? ? JSON.parse("{}") : JSON.parse(response.body)}
    end
  end

  class Office
    getter org_id : Int64
    getter person_id : String
    getter email : String = "owner-#{Random::Secure.hex(6)}@office.example"

    def initialize(password : String? = PASSWORD)
      @org_id, @person_id = Companies::CreateService.new.call("Office", "Ada Marsh", @email)
      Links::UseService.new.call(link, password) if password
    end

    # Somebody else who works here, and has joined.
    def add(name : String, access : AccessLevel) : {String, String}
      email = "#{name.downcase}-#{Random::Secure.hex(6)}@office.example"
      id = Companies.add_person(@org_id, name, email, access)
      Links::UseService.new.call(Links.issue(@org_id, id)[1], PASSWORD)
      {id, email}
    end

    def link : String
      Links.issue(@org_id, @person_id)[1]
    end

    def member(token : String) : Member
      Access.member(token) || raise "Nobody is signed in"
    end
  end
end
