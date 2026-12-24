require "../db/incoming_documents"

module Northstar::Work
  # Reads what a bill says out of a file.
  abstract class BillReader
    # The file was read and is not a bill this ledger can use. Trying again would not change that.
    class Unusable < Exception
    end

    # The reader itself failed; a later try may work.
    class Unavailable < Exception
    end

    class_property current : BillReader? { ClaudeReader.from_env }

    abstract def read(content : IncomingDocuments::Content) : BillFacts
  end
end

require "./claude_reader"
