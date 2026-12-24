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
    # its work, or that Redis has forgotten, is started afresh.
    def self.start(item : WorkItem) : Nil
      input = Input.new(item.org_id, item.input["documentId"].as_s, item.id)
      Books.change(item.org_id) do |books|
        documents = IncomingDocuments.new(books)
        next Outbox.close(item.id) unless documents.find!(input.document_id).status.received?
        id = "intake-#{item.id}-#{item.attempts}"
        next if item.attempts > 0 && documents.run_id(input.document_id).try { |previous| going?(previous) }
        Azu::Runs.start(NAME, input, actor: Azu::Runs::Actor.new("system"), id: id)
        documents.followed_by(input.document_id, id)
      end
    end

    private def self.going?(id : String) : Bool
      Azu::Runs.state(id).try { |state| !state.closed? } || false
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
