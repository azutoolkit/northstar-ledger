module Northstar
  # Which entries go to the accounting software, and how far that got.
  module Queries::Exports
    extend self

    # Every entry an export is for: from its first day on, and what is about the opening balances only if it wants those.
    # The first three arguments are the organization, the first day and whether opening balances belong to it.
    private EXPORTED = <<-SQL
      WITH opening AS (
        SELECT id FROM journal_entries WHERE org_id = $1 AND source_type = 'OPENING'
        UNION ALL
        SELECT back.id FROM journal_entries posted JOIN journal_entries back ON back.org_id = posted.org_id AND back.reverses_id = posted.id
        WHERE posted.org_id = $1 AND posted.source_type = 'OPENING'
      ), ours AS (
        SELECT entry.* FROM journal_entries entry LEFT JOIN opening ON opening.id = entry.id
        WHERE entry.org_id = $1 AND CASE WHEN opening.id IS NULL THEN entry.posting_date >= $2::text::date ELSE $3::boolean END
      )
      SQL

    # One of ours with an account that goes nowhere. The export is the fourth argument.
    private UNMATCHED = <<-SQL
      EXISTS (
        SELECT 1 FROM journal_lines line WHERE line.org_id = $1 AND line.entry_id = ours.id
          AND line.account NOT IN (SELECT account FROM export_accounts WHERE org_id = $1 AND export_id = $4 AND outside_id IS NOT NULL)
      )
      SQL

    def counts(org_id : Int64, export : Export, first_day : Day) : ExportCounts
      Queries.one(org_id, <<-SQL, Dates::WIRE.format(first_day), export.opening, export.id, export.started_at, as: ExportCounts)
        #{EXPORTED}
        SELECT count(*) AS all, count(*) FILTER (WHERE status = 'SENT') AS sent, count(*) FILTER (WHERE status = 'REFUSED') AS refused,
          count(*) FILTER (WHERE status IS NULL AND EXISTS (
            SELECT 1 FROM exported_entries first WHERE first.org_id = $1 AND first.export_id = $4 AND first.entry_id = ours.reverses_id AND first.status = 'REFUSED'
          )) AS held,
          max(asked_at) FILTER (WHERE status = 'SENT') AS last_sent_at,
          (SELECT count(*) FROM journal_entries WHERE org_id = $1 AND posted_at > $5 AND id NOT IN (SELECT id FROM ours)) AS early
        FROM ours LEFT JOIN exported_entries sent ON sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.id
        SQL
    end

    # Those that were refused, or have been asked about for a long time without an answer. The first ones first.
    def unsent(org_id : Int64, export : Export, patience : Int32, most : Int32) : Array(UnsentEntry)
      Queries.all(org_id, <<-SQL, export.id, patience, most, as: UnsentEntry)
        SELECT entry.id, entry.number, entry.posting_date, entry.description, COALESCE(sent.reason, 'There was no answer yet.') AS reason,
          sent.status = 'REFUSED' AS refused,
          COALESCE(date_trunc('month', back.posting_date) = date_trunc('month', entry.posting_date), false) AS taken_back, back.posting_date AS taken_back_on
        FROM exported_entries sent JOIN journal_entries entry ON entry.org_id = sent.org_id AND entry.id = sent.entry_id
        LEFT JOIN journal_entries back ON back.org_id = entry.org_id AND back.reverses_id = entry.id
        WHERE sent.org_id = $1 AND sent.export_id = $2 AND (sent.status = 'REFUSED' OR (sent.status = 'SENDING' AND sent.attempts >= $3))
        ORDER BY entry.number LIMIT $4
        SQL
    end

    # How many somebody has to look at. What was taken back within its month is missing in no month.
    def missing(org_id : Int64, export : Export) : Int32
      Queries.one(org_id, <<-SQL, export.id, as: Int64).to_i
        SELECT count(*) FROM exported_entries sent JOIN journal_entries entry ON entry.org_id = sent.org_id AND entry.id = sent.entry_id
        LEFT JOIN journal_entries back ON back.org_id = entry.org_id AND back.reverses_id = entry.id
        WHERE sent.org_id = $1 AND sent.export_id = $2 AND sent.status = 'REFUSED'
          AND date_trunc('month', back.posting_date) IS DISTINCT FROM date_trunc('month', entry.posting_date)
        SQL
    end

    # Entries nobody asked about yet, the first ones first. One that takes back another waits until that one is there, and one with an
    # account that has no counterpart, such as an account that is new here, until somebody chose one.
    def next_ones(org_id : Int64, export : Export, first_day : Day, most : Int32) : Array(String)
      Queries.all(org_id, <<-SQL, Dates::WIRE.format(first_day), export.opening, export.id, most, as: String)
        #{EXPORTED}
        SELECT ours.id FROM ours
        WHERE NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.id)
          AND NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.reverses_id AND sent.status <> 'SENT')
          AND NOT #{UNMATCHED}
        ORDER BY ours.number LIMIT $5
        SQL
    end

    # Those whose answer was lost before `before`, and those somebody wants to try again, by how often they were asked about.
    def unanswered(org_id : Int64, export : Export, before : Time, attempts : Range(Int32, Int32?), most : Int32) : Array(String)
      Queries.all(org_id, <<-SQL, export.id, before, attempts.begin, attempts.end || Int32::MAX, most, as: String)
        SELECT entry_id FROM exported_entries WHERE org_id = $1 AND export_id = $2 AND status = 'SENDING' AND (asked_at IS NULL OR asked_at < $3)
          AND attempts BETWEEN $4 AND $5
        ORDER BY asked_at NULLS FIRST, entry_id LIMIT $6
        SQL
    end

    # The first month anything is dated, leaving out opening balances: with those, a new company there can start from nothing.
    def first_month(org_id : Int64) : Day?
      Queries.one(org_id, <<-SQL, as: Time?).try(&.to_utc)
        SELECT date_trunc('month', min(entry.posting_date))::date FROM journal_entries entry
        LEFT JOIN journal_entries first ON first.org_id = entry.org_id AND first.id = entry.reverses_id
        WHERE entry.org_id = $1 AND entry.source_type <> 'OPENING' AND first.source_type IS DISTINCT FROM 'OPENING'
        SQL
    end

    # Those nobody asked about yet that an account without a counterpart keeps here.
    def unmatched(org_id : Int64, export : Export, first_day : Day) : Int64
      Queries.one(org_id, <<-SQL, Dates::WIRE.format(first_day), export.opening, export.id, as: Int64)
        #{EXPORTED}
        SELECT count(*) FROM ours WHERE #{UNMATCHED}
          AND NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.id)
        SQL
    end
  end
end
