require "http/server"
require "base64"
require "json"

module Northstar::Specs
  # Stands in for the Claude API on a local port. The "PDF" it is sent holds the answer it gives, after the first line:
  # so each example says in one place what the bill is and what the model makes of it.
  class FakeClaude
    getter requests = [] of JSON::Any
    getter headers = [] of HTTP::Headers
    getter url : String
    # How many calls to answer with "overloaded" first.
    property failures = 0
    # What happens before it answers.
    property meanwhile : Proc(Nil)?

    def initialize
      @server = HTTP::Server.new do |context|
        body = JSON.parse(context.request.body || "null")
        @requests << body
        @headers << context.request.headers
        if @failures > 0
          @failures -= 1
          context.response.status_code = 529
          next
        end
        @meanwhile.try(&.call)
        context.response.content_type = "application/json"
        context.response.print(message(body))
      end
      address = @server.bind_tcp("127.0.0.1", 0)
      @url = "http://#{address}"
      spawn { @server.listen }
    end

    # A file whose reading ends in `answer`.
    def self.pdf(answer : String, stop_reason : String = "end_turn") : Bytes
      "%PDF-1.7 #{stop_reason} #{Random::Secure.hex(4)}\n#{answer}".to_slice
    end

    def self.answer(**changes) : String
      {
        is_bill: true, vendor: "Tidewater Packaging", number: "TP-#{Random::Secure.hex(3)}", bill_date: "2026-12-20", due_date: "2027-01-19",
        currency: "USD", total: "412.50", lines: [{description: "Boxes", amount: "400.00"}, {description: "Shipping", amount: "12.50"}],
        bank_last4: "5561", purchase_order: nil, account: "5050", summary: "Boxes for December.",
      }.merge(changes).to_json
    end

    private def message(body : JSON::Any) : String
      file = String.new(Base64.decode(body["messages"][0]["content"][0]["source"]["data"].as_s))
      first, _, answer = file.partition('\n')
      {
        type: "message", role: "assistant", stop_reason: first.split(' ')[1], usage: {input_tokens: 10, output_tokens: 5},
        content: [{type: "thinking", thinking: "", signature: "x"}, {type: "text", text: answer}],
      }.to_json
    end
  end

  # `northstar work`, as it runs in production, so that it can be killed.
  class WorkerProcess
    BINARY = File.expand_path("../../bin/northstar", __DIR__)
    LOG    = File.join(Dir.tempdir, "northstar-worker.log")
    REDIS  = ENV.fetch("TEST_REDIS_URL", "redis://127.0.0.1:6379/1")

    def initialize(@claude : FakeClaude)
      @process = nil.as(Process?)
    end

    def start : Nil
      environment = {
        "DATABASE_URL" => ENV["DATABASE_URL"], "REDIS_URL" => REDIS, "ANTHROPIC_API_KEY" => "spec-only", "ANTHROPIC_BASE_URL" => @claude.url,
        "CRYSTAL_ENV" => "test", "LOG_LEVEL" => "error", "MAIL_URL" => "log:",
      }
      File.open(LOG, "a") { |log| @process = Process.new(BINARY, ["work"], env: environment, output: log, error: log) }
    end

    # As a crash would: nothing is finished or handed back.
    def kill : Nil
      @process.try { |process| process.signal(Signal::KILL); process.wait }
      @process = nil
    end

    def stop : Process::Status?
      @process.try { |process| process.terminate; process.wait }
    ensure
      @process = nil
    end

    def self.empty_redis : Nil
      Process.run("redis-cli", ["-u", REDIS, "flushdb"])
    end
  end
end
