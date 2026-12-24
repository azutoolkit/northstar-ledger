module Northstar
  # Turns what was read into a proposal.
  class BillIntake::Propose
    def perform(input : Input, context : JoobQPro::Workflows::ActivityContext) : Bool
      propose(input)
      true
    end

    def propose(input : Input) : Nil
      input.check
      Books.change(input.org_id) do |books|
        documents = IncomingDocuments.new(books)
        document = documents.find!(input.document_id)
        next unless document.status.received?
        facts = documents.facts(input.document_id) || raise "Document #{input.document_id} was not read"
        Documents::ProposeService.new(books, books.now).call(document, facts)
      end
    end
  end
end
