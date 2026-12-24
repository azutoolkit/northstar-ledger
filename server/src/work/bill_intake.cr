require "azu/runs"
require "../ledger/commands"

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

      # It comes back from Redis, where somebody else may have written it.
      def check : Nil
        return if Outbox.belongs?(work_id, org_id, "intake", {"documentId" => document_id})
        raise "Work #{work_id} is not about document #{document_id} of organization #{org_id}"
      end
    end

    # Whether there is a bill to go on with.
    class Read
      def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
        finish(input, last_try: context.attempt >= ATTEMPTS)
      end

      def finish(input : Input, *, last_try : Bool) : Bool
        input.check
        read(input)
      rescue ex : Documents::BillReader::Unusable
        give_up(input, ex.message.to_s)
      rescue ex
        # Whatever went wrong, it ends: an outsider's bill must not be read, and paid for, for ever.
        raise ex unless last_try
        Outbox::Log.error(exception: ex) { "Document #{input.document_id} could not be read" }
        # Work that belongs to another document says nothing about this one.
        input.check
        give_up(input, ex.is_a?(Documents::BillReader::Unavailable) ? "Reading files is not working right now. Try again later." : "This file could not be read.")
      end

      private def read(input : Input) : Bool
        documents, document, facts = Books.change(input.org_id) do |books|
          documents = IncomingDocuments.new(books)
          {documents, documents.find!(input.document_id), documents.facts(input.document_id)}
        end
        return document.status.proposed? unless document.status.received?
        facts ||= read(documents.content(input.document_id) || raise "Document #{input.document_id} has no content")
        Documents::BillAnswer.checked(facts)
        Books.change(input.org_id) { |books| IncomingDocuments.new(books).keep_facts(input.document_id, facts) }
        true
      end

      private def read(content : IncomingDocuments::Content) : BillFacts
        reader = Documents::BillReader.current || raise Documents::BillReader::Unusable.new("Reading files is not set up.")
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
        BillIntake.propose(input)
        true
      end
    end

    class Post
      def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
        BillIntake.post(input)
      end
    end

    def self.propose(input : Input) : Nil
      input.check
      Books.change(input.org_id) do |books|
        documents = IncomingDocuments.new(books)
        document = documents.find!(input.document_id)
        next unless document.status.received?
        facts = documents.facts(input.document_id) || raise "Document #{input.document_id} was not read"
        Documents::ProposeService.new(books, books.now).call(document, facts)
      end
    end

    # Posting is a command of the agent's, kept with everybody else's. Whether the bill still waits for a person.
    def self.post(input : Input) : Bool
      input.check
      Books.change(input.org_id) do |books|
        documents = IncomingDocuments.new(books)
        document = documents.find!(input.document_id)
        proposal = document.proposal_id.try { |found| books.proposal(found) } || raise "Document #{input.document_id} has no proposal"
        # Later on it is for people: whoever ran this step again could otherwise have it posted after all.
        next proposal.status.pending? unless document.status.received?
        posted = post(books, proposal)
        documents.finished(input.document_id)
        Outbox.close(input.work_id)
        !posted && proposal.status.pending?
      end
    end

    # The posting and its record commit together. A repeat finds the proposal decided and does nothing.
    private def self.post(books : Books, proposal : Proposal) : Bool
      agent = books.agent(Documents::ProposeService::AGENT).id
      return false unless approved = Proposals::PostAutomaticallyService.new(books, agent, books.now).call(proposal.id)
      command = JSON.parse({do: "post automatically", with: {proposalId: proposal.id, revision: proposal.revision}}.to_json)
      books.add_receipt("#{Commands::AUTOMATIC}#{proposal.id}-r#{proposal.revision}", Receipt.new(actor_id: agent, command: command, outcome: JSON.parse(approved.to_json)))
      true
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
