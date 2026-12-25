module Northstar
  # Reads what a bill says out of a file.
  abstract class Documents::BillReader
    # The file was read and is not a bill this ledger can use. Trying again would not change that.
    class Unusable < Exception
    end

    # The reader itself failed; a later try may work.
    class Unavailable < Exception
    end

    class_property current : BillReader? { Documents::ClaudeReader.from_env }

    # `accounts` are those of the company a bill can be charged to.
    abstract def read(content : IncomingDocuments::Content, accounts : Array(Account)) : BillFacts
  end
end

require "./claude_reader"
