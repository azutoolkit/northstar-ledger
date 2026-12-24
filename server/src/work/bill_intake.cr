require "azu/runs"
require "../ledger/commands"
require "../ledger/intake"
require "./bill_reader"

module Northstar::Work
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
    end

    # Whether there is a bill to go on with.
    class Read
      def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
        documents, document, facts = Books.change(input.org_id) do |books|
          documents = IncomingDocuments.new(books)
          {documents, documents.find!(input.document_id), documents.facts(input.document_id)}
        end
        return document.status.proposed? unless document.status.received?
        facts ||= read(documents.content(input.document_id) || raise "Document #{input.document_id} has no content")
        BillAnswer.checked(facts)
        Books.change(input.org_id) { |books| IncomingDocuments.new(books).keep_facts(input.document_id, facts) }
        true
      rescue ex : BillReader::Unusable
        give_up(input, ex.message.to_s)
      rescue ex : BillReader::Unavailable
        raise ex if context.attempt < ATTEMPTS
        give_up(input, "Reading files is not working right now. Try again later.")
      end

      private def read(content : IncomingDocuments::Content) : BillFacts
        reader = BillReader.current || raise BillReader::Unusable.new("Reading files is not set up.")
        reader.read(content)
      end

      private def give_up(input : Input, problem : String) : Bool
        Books.change(input.org_id) do |books|
          IncomingDocuments.new(books).failed(input.document_id, problem)
          Outbox.close(input.work_id)
        end
        false
      end
    end

    class Propose
      def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
        Books.change(input.org_id) do |books|
          documents = IncomingDocuments.new(books)
          facts = documents.facts(input.document_id) || raise "Document #{input.document_id} was not read"
          Intake.new(books, books.now).propose(documents.find!(input.document_id), facts)
        end
        true
      end
    end

    # Posting is a command of the agent's, kept with everybody else's. Whether the bill still waits for a person.
    class Post
      def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
        Books.change(input.org_id) do |books|
          documents = IncomingDocuments.new(books)
          id = documents.find!(input.document_id).proposal_id
          proposal = id.try { |found| books.proposal(found) } || raise "Document #{input.document_id} has no proposal"
          posted = post(books, proposal)
          documents.finished(input.document_id)
          Outbox.close(input.work_id)
          !posted && proposal.status.pending?
        end
      end

      # The posting and its record commit together. A repeat finds the proposal decided and does nothing.
      private def post(books : Books, proposal : Proposal) : Bool
        agent = books.agent(Intake::AGENT).id
        return false unless approved = Approvals.new(books, agent, books.now).post_automatically(proposal.id)
        command = JSON.parse({do: "post automatically", with: {proposalId: proposal.id, revision: proposal.revision}}.to_json)
        books.add_receipt("#{Commands::AUTOMATIC}#{proposal.id}-r#{proposal.revision}", Receipt.new(actor_id: agent, command: command, outcome: JSON.parse(approved.to_json)))
        true
      end
    end

    Azu::Runs.define NAME do
      step :read, Read, timeout: 5.minutes, retry: retry_policy(attempts: ATTEMPTS, initial: 5.seconds, maximum: 5.minutes)
      step :propose, Propose, only_if: output(:read), retry: retry_policy(attempts: 10, initial: 1.second, maximum: 5.minutes)
      step :post, Post, only_if: output(:read), retry: retry_policy(attempts: 10, initial: 1.second, maximum: 5.minutes)
      wait_for :decision, signal: :decision, only_if: output(:post)
    end

    # Starts the run for a row of the outbox. A run that is still going is left alone; one that ended without finishing
    # its work, or that Redis has forgotten, is started afresh.
    def self.start(item : Item) : Nil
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
