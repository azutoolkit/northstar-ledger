module Northstar
  # Whether there is a bill to go on with.
  class BillIntake::Read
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
      accounts = Books.view(input.org_id, &.chart).billable
      facts ||= read(accounts, documents.content(input.document_id) || raise "Document #{input.document_id} has no content")
      Documents::BillAnswer.checked(facts)
      Books.change(input.org_id) { |books| IncomingDocuments.new(books).keep_facts(input.document_id, facts) }
      true
    end

    private def read(accounts : Array(Account), content : IncomingDocuments::Content) : BillFacts
      reader = Documents::BillReader.current || raise Documents::BillReader::Unusable.new("Reading files is not set up.")
      reader.read(content, accounts)
    end

    private def give_up(input : Input, problem : String) : Bool
      Books.change(input.org_id) do |books|
        IncomingDocuments.new(books).failed(input.document_id, problem)
        Outbox.close(input.work_id)
      end
      false
    end
  end
end
