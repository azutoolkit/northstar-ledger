require "spec"
ENV["CRYSTAL_ENV"] = "test"
ENV["DATABASE_URL"] = ENV.fetch("TEST_DATABASE_URL", "postgres://northstar@127.0.0.1:5432/northstar_test")
ENV["NORTHSTAR_SECRET"] = "spec-only-" * 4
ENV["MAIL_URL"] = "memory:"
ENV["MAIL_FROM"] = "Northstar <books@northstar.example>"
ENV["REDIS_URL"] = ENV.fetch("TEST_REDIS_URL", "redis://127.0.0.1:6379/1")
require "../src/northstar"
require "azu/testing"
require "./support/company_guard"

Log.setup(:fatal)

Spec.before_suite do
  Northstar.migrate
  Northstar::Specs::CompanyGuard.begin
end

module Northstar::Specs
  Passwords.cost = 4
  APP = Northstar.app(sample: true)

  # A sample company of its own for one example, reached the way a browser reaches it.
  class Company
    getter org_id : Int64
    @client = Azu::Testing::Client.new(APP, Northstar.handlers(APP))
    @keys = 0

    # The company the interface shows, or one with other books.
    def initialize(start : Snapshot? = nil)
      if start
        @org_id = Samples::CreateService.new.call(start)
        @client.cookies["northstar"] = Access.issue(@org_id, start.people.find!(&.owner?).id)
        return
      end
      @client.post("/v1/sample", json: {} of String => String, headers: {"X-Requested-With" => "northstar"})
      @org_id = Access.member(token).as(Member).org_id
    end

    # What the browser's cookie holds.
    def token : String
      @client.cookies["northstar"]?.to_s
    end

    # Everything the company has, as no route answers it.
    def books : JSON::Any
      JSON.parse(Books::SnapshotReader.read_all(@org_id).to_json)
    end

    # What the interface starts with.
    def open_books : JSON::Any
      JSON.parse(get("/v1/books").body)
    end

    def get(path : String, actor : String = "elena") : Azu::Testing::Response
      @client.get(path, headers: {"X-Northstar-Person" => actor})
    end

    def send(path : String, body, actor : String = "elena", key : String = next_key, method : String = "POST") : Azu::Testing::Response
      @client.request(method, path, headers: {"X-Northstar-Person" => actor, "X-Requested-With" => "northstar", "Idempotency-Key" => key}, json: body)
    end

    def next_key : String
      "spec-key-#{@keys += 1}"
    end
  end

  # Runs SQL the way a program with a bug would: past every rule written in Crystal.
  def self.sql(statement : String, *args) : Nil
    DATABASE.with_connection(&.exec(statement, *args))
  end

  def self.refused_by(constraint : String, &) : Nil
    error = expect_raises(Exception) { yield }
    messages = [error.message, error.cause.try(&.message)].compact.join(" ")
    messages.should contain(constraint)
  end
end
