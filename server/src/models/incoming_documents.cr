require "digest/sha256"

module Northstar
  # The files and the data bills arrive as.
  class IncomingDocuments
    MAX_BYTES = 10 * 1024 * 1024

    # The bytes of a file, and what they are.
    record Content, media_type : String, bytes : Bytes do
      # What a file is called or claims to be is not asked: its first bytes say what it is.
      def self.of(bytes : Bytes) : self?
        signature = SIGNATURES.find { |_, start| bytes.size > start.size && bytes[0, start.size] == start }
        new(signature[0], bytes) if signature
      end

      SIGNATURES = {
        "application/pdf" => "%PDF-".to_slice,
        "image/png"       => Bytes[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        "image/jpeg"      => Bytes[0xFF, 0xD8, 0xFF],
      }

      def digest : String
        Digest::SHA256.hexdigest(bytes)
      end
    end

    def initialize(@books : Books)
    end

    # Keeps a document and asks the worker to read it. The same file again is the document that is already here; one
    # that failed or was dismissed gets another try. A bill that was typed in is known by its mark, so that it is not added
    # twice when its answer got lost and it was changed since.
    def add(name : String, content : Content, facts : BillFacts?, added_by : String) : IncomingDocument
      id = "doc-#{(facts.try(&.typed).try { |mark| Digest::SHA256.hexdigest(mark) } || content.digest)[0, 24]}"
      if existing = find(id)
        Northstar.refuse("wrong_state", "This bill was added already, as it was before. Change it in the queue.") unless same?(id, content)
        return existing if existing.status.received? || existing.status.proposed?
        return retry(existing)
      end
      DATABASE.insert.into(:documents).values(
        org_id: @books.org_id, id: id, name: name, media_type: content.media_type, content: content.bytes,
        digest: content.digest, status: DocumentStatus::RECEIVED.to_s, bill: facts.try { |found| JSON.parse(found.to_json) },
        added_by: added_by, added_at: @books.now,
      ).commit
      ask(id)
      find!(id)
    end

    def retry(document : IncomingDocument) : IncomingDocument
      change(document.id, status: DocumentStatus::RECEIVED.to_s, problem: nil)
      ask(document.id)
      find!(document.id)
    end

    def dismiss(document : IncomingDocument) : IncomingDocument
      change(document.id, status: DocumentStatus::DISMISSED.to_s)
      find!(document.id)
    end

    # Everything but the file.
    def self.summaries(rows : CQL::Query) : CQL::Query
      rows.select(:id, :name, :status, :problem, :proposal_id, :added_by, :added_at)
    end

    def find(id : String) : IncomingDocument?
      IncomingDocuments.summaries(rows).where(id: id).first(as: IncomingDocument)
    end

    def find!(id : String) : IncomingDocument
      find(id) || Northstar.refuse("not_found", "This document does not exist.")
    end

    def find_failed!(id : String) : IncomingDocument
      document = find!(id)
      Northstar.refuse("wrong_state", "This document did not fail.") unless document.status.failed?
      document
    end

    def content(id : String) : Content?
      row = rows.select(:media_type, :content).where(id: id).first(as: {media_type: String, content: Bytes})
      row.try { |found| Content.new(found[:media_type], found[:content]) }
    end

    def facts(id : String) : BillFacts?
      document = rows.select(:bill).where(id: id).first(as: {bill: JSON::Any?})
      document.try(&.[:bill]).try { |bill| BillFacts.from_json(bill.to_json) }
    end

    def keep_facts(id : String, facts : BillFacts) : Nil
      change_waiting(id, bill: JSON.parse(facts.to_json))
    end

    def failed(id : String, problem : String) : Nil
      change_waiting(id, status: DocumentStatus::FAILED.to_s, problem: problem)
    end

    # Shown as being read until it is known whether anybody has to look at the proposal.
    def became(id : String, proposal : Proposal) : Nil
      change(id, proposal_id: proposal.id)
    end

    def finished(id : String) : Nil
      change(id, status: DocumentStatus::PROPOSED.to_s, problem: nil)
    end

    def followed_by(id : String, run_id : String) : Nil
      change(id, run_id: run_id)
    end

    def run_id(id : String) : String?
      rows.select(:run_id).where(id: id).first(as: {run_id: String?}).try(&.[:run_id])
    end

    # The run that read a bill waits for its decision.
    def tell_run(proposal : Proposal) : Nil
      run = rows.select(:run_id).where(proposal_id: proposal.id).first(as: {run_id: String?}).try(&.[:run_id])
      return unless run
      Outbox.add(@books.org_id, "decision", "#{proposal.id}-r#{proposal.revision}", {runId: run, status: proposal.status.to_s})
    end

    private def same?(id : String, content : Content) : Bool
      !rows.select(:id).where(id: id, digest: content.digest).first(as: {id: String}).nil?
    end

    private def ask(id : String) : Nil
      Outbox.add(@books.org_id, "intake", "#{id}-#{Random::Secure.hex(4)}", {documentId: id})
    end

    # Only while it is still being read: a run from before the database was restored may come late.
    private def change_waiting(id : String, **values) : Nil
      DATABASE.update.table(:documents).set(**values).where(org_id: @books.org_id, id: id, status: DocumentStatus::RECEIVED.to_s).commit
    end

    private def change(id : String, **values) : Nil
      DATABASE.update.table(:documents).set(**values).where(org_id: @books.org_id, id: id).commit
    end

    private def rows : CQL::Query
      DATABASE.query.from(:documents).where(org_id: @books.org_id)
    end
  end
end
