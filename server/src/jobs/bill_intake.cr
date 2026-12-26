require "azu/runs"

module Northstar
  # From a file to a decision: read it, propose a bill, post it if nobody has to look, and otherwise wait until somebody
  # has. Every step reads what is already done from PostgreSQL, so a step that runs again changes nothing.
  module BillIntake
    NAME     = "bill-intake"
    ATTEMPTS = 6

    struct Input
      include JSON::Serializable
      @[JSON::Field(key: "orgId")]
      getter org_id : Int64
      @[JSON::Field(key: "documentId")]
      getter document_id : String
      # The outbox row this is the work of.
      @[JSON::Field(key: "workId")]
      getter work_id : Int64

      def initialize(@org_id, @document_id, @work_id)
      end

      # It comes back from Redis, where somebody else may have written it.
      def check : Nil
        return if Outbox.belongs?(work_id, org_id, "intake", {"documentId" => document_id})
        raise "Work #{work_id} is not about document #{document_id} of organization #{org_id}"
      end
    end

    # Starts the run for a row of the outbox. A run that is still going is left alone; one that ended without finishing
    # its work, or that Redis has forgotten, is started afresh. Its name is noted before it starts, so one that never came
    # to start is not taken for one that did, and it was never used before: Redis may know more than a restored database.
    def self.start(item : WorkItem) : Nil
      input = Input.new(item.org_id, item.input["documentId"].as_s, item.id)
      id = Books.change(item.org_id) do |books|
        documents = IncomingDocuments.new(books)
        unless documents.find!(input.document_id).status.received?
          Outbox.close(item.id)
          next
        end
        previous = documents.run_id(input.document_id) if item.attempts > 0
        if previous && (run = open_run(previous))
          next unless outdated?(run, documents, input.document_id)
          Azu::Runs.client.terminate(previous, "the database was restored")
        end
        "intake-#{item.id}-#{Random::Secure.hex(8)}".tap { |fresh| documents.followed_by(input.document_id, fresh) }
      end
      Azu::Runs.start(NAME, input, actor: Azu::Runs::Actor.new("system"), id: id) if id
    end

    private def self.open_run(id : String) : JoobQPro::Workflows::State?
      Azu::Runs.state(id).try { |state| state unless state.closed? }
    end

    # Whether a run has done more than the database knows, which then was restored from before that. Asked while the document
    # still waits to be read.
    private def self.outdated?(run : JoobQPro::Workflows::State, documents : IncomingDocuments, id : String) : Bool
      done = ->(step : String) { run.steps[step]?.try(&.status.completed?) || false }
      done.call("post") || (done.call("propose") && documents.find!(id).proposal_id.nil?) || (done.call("read") && documents.facts(id).nil?)
    end
  end
end

require "./bill_intake/*"

module Northstar
  module BillIntake
    # Redis keeps these names for every bill that is being read, so they stay when a type gets another one.
    READ    = "Northstar::Work::BillIntake::Read"
    PROPOSE = "Northstar::Work::BillIntake::Propose"
    POST    = "Northstar::Work::BillIntake::Post"

    Azu::Runs.define NAME do
      activity READ, Read
      activity PROPOSE, Propose
      activity POST, Post
      step :read, READ, timeout: 5.minutes, retry: retry_policy(attempts: ATTEMPTS, initial: 5.seconds, maximum: 5.minutes)
      step :propose, PROPOSE, only_if: output(:read), retry: retry_policy(attempts: 10, initial: 1.second, maximum: 5.minutes)
      step :post, POST, only_if: output(:read), retry: retry_policy(attempts: 10, initial: 1.second, maximum: 5.minutes)
      wait_for :decision, signal: :decision, only_if: output(:post)
    end
  end
end
