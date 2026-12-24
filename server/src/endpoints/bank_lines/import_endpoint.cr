require "digest/sha256"

module Northstar
  struct BankLines::ImportEndpoint
    include Azu::Endpoint(BankLines::ImportRequest, Azu::Response::Json(BankLines::ImportResponse))
    include CommandEndpoint
    max_body_size 4_194_304
    summary "Add the lines of a bank statement"
    post "/v1/bank-lines/import"

    def call : Azu::Response::Json(BankLines::ImportResponse)
      input = import_request
      kept = {name: Documents::BillAnswer.clean(input.name), digest: Digest::SHA256.hexdigest(input.content)}
      # Before the books are held for this company: nobody should wait for a file to be read.
      lines = read(input.content)
      perform(kept, BankLines::ImportResponse) do |books, actor, now|
        imported = BankLines::ImportService.new(books, actor, now).call(lines)
        Work::BankMatching.ask(books) if imported.added > 0
        imported
      end
    end

    private def read(content : String) : Array(BankLines::Statement::Line)
      BankLines::Statement.read(content)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
