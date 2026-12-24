require "spec"
ENV["CRYSTAL_ENV"] = "test"
ENV["DATABASE_URL"] = ENV.fetch("TEST_DATABASE_URL", "postgres://northstar@127.0.0.1:5432/northstar_test")
ENV["MAIL_URL"] = "memory:"
ENV["MAIL_FROM"] = "Northstar <books@northstar.example>"
ENV["REDIS_URL"] = ENV.fetch("TEST_REDIS_URL", "redis://127.0.0.1:6379/1")
require "../src/northstar"
require "azu/testing"

Log.setup(:fatal)

Spec.before_suite do
  Northstar.migrator.up
end

module Northstar::Specs
  APP = Northstar.app(sample: true)

  # A sample company of its own for one example, reached the way a browser reaches it.
  class Company
    getter tokens : Hash(String, String)
    getter org_id : Int64
    @client = Azu::Testing::Client.new(APP, Northstar.handlers(APP))
    @keys = 0

    def initialize
      @tokens = Hash(String, String).from_json(@client.post("/v1/sample", json: {} of String => String).body)
      @org_id = Access.member(@tokens["elena"]).as(Member).org_id
    end

    def books : JSON::Any
      JSON.parse(get("/v1/books").body)
    end

    def get(path : String, actor : String = "elena") : Azu::Testing::Response
      @client.get(path, headers: {"Authorization" => "Bearer #{tokens[actor]}"})
    end

    def send(path : String, body, actor : String = "elena", key : String = next_key, method : String = "POST") : Azu::Testing::Response
      @client.request(method, path, headers: {"Authorization" => "Bearer #{tokens[actor]}", "Idempotency-Key" => key}, json: body)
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
