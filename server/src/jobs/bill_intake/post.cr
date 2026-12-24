module Northstar
  # Posts a bill nobody has to look at.
  class BillIntake::Post
    def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
      post(input)
    end

    # Posting is a command of the agent's, kept with everybody else's. Whether the bill still waits for a person.
    def post(input : Input) : Bool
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
    private def post(books : Books, proposal : Proposal) : Bool
      agent = books.agent(Documents::ProposeService::AGENT).id
      return false unless approved = Proposals::PostAutomaticallyService.new(books, agent, books.now).call(proposal.id)
      command = JSON.parse({do: "post automatically", with: {proposalId: proposal.id, revision: proposal.revision}}.to_json)
      books.add_receipt("#{Commands::OnceService::AUTOMATIC}#{proposal.id}-r#{proposal.revision}", Receipt.new(actor_id: agent, command: command, outcome: JSON.parse(approved.to_json)))
      true
    end
  end
end
