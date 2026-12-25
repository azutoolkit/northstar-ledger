module Northstar
  # The one way a vendor's credit gets into the books, whoever decided it.
  module VendorCredits::Posting
    private def post_credit(credit : VendorCredit, posting_date : Day) : {VendorCredit, JournalEntry}
      vendor = @books.vendor(credit.vendor_id).try(&.name) || "Unknown vendor"
      entry = journal.post EntryDraft.new(
        posting_date: posting_date, source: Source.new(type: SourceType::VENDOR_CREDIT, id: credit.id), description: "#{vendor}, credit #{credit.number}",
        lines: credit.credit_lines, idempotency_key: "credit-#{credit.id}",
      )
      recorded = credit.copy_with(entry_id: entry.id)
      @books.add_vendor_credit(recorded)
      {recorded, entry}
    end
  end
end
