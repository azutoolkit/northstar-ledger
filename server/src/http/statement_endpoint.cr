require "../ledger/statement"
require "../work/bank_matching"
require "./command_endpoint"

module Northstar::Http
  struct ImportStatementRequest
    include Azu::Request
    getter name : String
    # The text of the CSV file.
    getter content : String
    validate name, presence: true, size: 1..200
  end

  struct ImportStatementEndpoint
    include Azu::Endpoint(ImportStatementRequest, Azu::Response::Json(StatementImported))
    include CommandEndpoint
    max_body_size 4_194_304
    summary "Add the lines of a bank statement"
    post "/v1/bank-lines/import"

    def call : Azu::Response::Json(StatementImported)
      input = import_statement_request
      kept = {name: Work::BillAnswer.clean(input.name), digest: Digest::SHA256.hexdigest(input.content)}
      # Before the books are held for this company: nobody should wait for a file to be read.
      lines = read(input.content)
      perform(kept, StatementImported) do |books, _actor, now|
        imported = StatementImport.new(books, now).add(lines)
        Work::BankMatching.ask(books) if imported.added > 0
        imported
      end
    end

    private def read(content : String) : Array(Statement::Line)
      Statement.read(content)
    rescue ex : Refusal
      raise Http.error(ex)
    end
  end
end
