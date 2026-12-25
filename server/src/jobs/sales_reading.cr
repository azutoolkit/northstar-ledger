module Northstar
  # Has a contract, a quote, an order or an invoice read. It asks somebody outside, so it goes through `Outbox.attend`.
  module SalesReading
    extend self

    KIND = "sales-reading"
    # How long to wait after each time the reader was silent. After the last one a person decides.
    PAUSES = [10.seconds, 30.seconds, 2.minutes, 5.minutes]
    TRIES  = PAUSES.size + 1
    # Reading takes a minute or more. The worker's other places are kept for banks, payments and mails.
    AT_ONCE = 2
    TURN    = 3.seconds

    @@reading = Atomic(Int32).new(0)

    # Belongs in the transaction that adds the file.
    def ask(books : Books, id : String) : Nil
      Outbox.add(books.org_id, KIND, "#{id}-#{Random::Secure.hex(4)}", {documentId: id})
    end

    def perform(item : WorkItem) : Time::Span?
      # Waiting for a turn is no try.
      return TURN if @@reading.add(1) >= AT_ONCE
      read(item.org_id, item.input["documentId"].as_s)
    ensure
      @@reading.sub(1)
    end

    private def read(org_id : Int64, id : String) : Time::Span?
      # Counted before anybody is asked: a file that ends the worker must not be read, and paid for, for ever.
      content, today, try = start(org_id, id) || return
      facts = reader.read(content, today)
      finish(org_id, id) do |books, files|
        next files.failed(id, "This was sent to #{books.organization.name}. Add it as a bill in the queue.") if SalesDocuments::Answer.for_buyer?(facts, books.organization.name)
        files.read(id, facts)
      end
    rescue ex : Documents::BillReader::Unusable
      finish(org_id, id) { |_, files| files.failed(id, ex.message.to_s) }
    rescue ex : Documents::BillReader::Unavailable
      Outbox::Log.warn { "File #{id} was not read: #{ex.message}" }
      pause = try.try { |count| PAUSES[count - 1]? }
      pause || finish(org_id, id) { |_, files| files.failed(id, "Reading files is not working right now. Try again later.") }
    rescue ex
      # Nothing was started, so nobody was asked, and the outbox tries again.
      raise ex unless try
      # Whatever went wrong, it ends, and a person hears of it.
      Outbox::Log.error(exception: ex) { "File #{id} could not be read" }
      PAUSES[try - 1]? || finish(org_id, id) { |_, files| files.failed(id, "This file could not be read.") }
    end

    private def reader : SalesDocuments::Reader
      SalesDocuments::Reader.current || raise Documents::BillReader::Unusable.new("Reading files is not set up.")
    end

    private def start(org_id : Int64, id : String) : {IncomingDocuments::Content, Day, Int32}?
      Books.change(org_id) do |books|
        files = SalesDocuments::Files.new(books)
        next unless files.find!(id).status.received?
        try = files.count_try(id)
        if try > TRIES
          files.failed(id, "This file could not be read.")
          next
        end
        {files.content(id) || raise("File #{id} has no content"), Dates.of(books.now), try}
      end
    end

    # Somebody else may have read it meanwhile, or put it away. The first answer counts.
    private def finish(org_id : Int64, id : String, & : Books, SalesDocuments::Files -> _) : Nil
      Books.change(org_id) do |books|
        files = SalesDocuments::Files.new(books)
        yield books, files if files.find!(id).status.received?
        nil
      end
    end
  end
end
