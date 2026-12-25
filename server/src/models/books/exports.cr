module Northstar
  # What goes to the accounting software beside these books, and how far it got.
  class Books
    # Every entry an export is for: from its first day on, and what is about the opening balances only if it wants those.
    # The first three arguments are the organization, the first day and whether opening balances belong to it.
    EXPORTED = <<-SQL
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
    UNMATCHED = <<-SQL
      EXISTS (
        SELECT 1 FROM journal_lines line WHERE line.org_id = $1 AND line.entry_id = ours.id
          AND line.account NOT IN (SELECT account FROM export_accounts WHERE org_id = $1 AND export_id = $4 AND outside_id IS NOT NULL)
      )
      SQL

    def accounting_connection : Connection?
      connections.find { |one| one.accounting? && !one.status.disconnected? }
    end

    def export(id : String) : Export?
      rows(:exports).where(id: id).first(as: Export)
    end

    def export_of(connection : Connection) : Export?
      return if connection.status.choosing?
      rows(:exports).where(service: connection.service, company_id: Export.company_of(connection)).first(as: Export)
    end

    # Whether entries were meant for one part of a company there.
    def exports_to_places?(service : String, account_id : String) : Bool
      rows(:exports).select(:company_id).where(service: service).all(as: String).any?(&.starts_with?("#{account_id}/"))
    end

    def save_export(export : Export) : Nil
      fields = {
        company_name: export.company_name, choices: json(export.choices), read_at: export.read_at, first_day: export.first_day,
        opening: export.opening, started_by: export.started_by, started_at: export.started_at, revision: export.revision,
      }
      if export(export.id)
        DATABASE.update.table(:exports).set(**fields).where(org_id: org_id, id: export.id).commit
      else
        DATABASE.insert.into(:exports).values(**fields, org_id: org_id, id: export.id, service: export.service, company_id: export.company_id).commit
      end
    end

    # Which account there each of ours goes to.
    def export_accounts(export : Export) : Hash(String, String)
      rows(:export_accounts).select(:account, :outside_id).where(export_id: export.id).all(as: {account: String, outside_id: String?})
        .compact_map { |row| row[:outside_id].try { |id| {row[:account], id} } }.to_h
    end

    def save_export_account(export : Export, account : String, outside_id : String?) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, org_id, export.id, account, outside_id))
        INSERT INTO export_accounts (org_id, export_id, account, outside_id) VALUES ($1, $2, $3, $4)
        ON CONFLICT (org_id, export_id, account) DO UPDATE SET outside_id = $4
        SQL
    end

    def export_counts(export : Export, first_day : Day) : ExportCounts
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, Dates::WIRE.format(first_day), export.opening, export.id, export.started_at, as: ExportCounts))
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
    def unsent_entries(export : Export, patience : Int32, most : Int32) : Array(UnsentEntry)
      DATABASE.with_connection(&.query_all(<<-SQL, org_id, export.id, patience, most, as: UnsentEntry))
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
    def missing_entries(export : Export) : Int32
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, export.id, as: Int64)).to_i
        SELECT count(*) FROM exported_entries sent JOIN journal_entries entry ON entry.org_id = sent.org_id AND entry.id = sent.entry_id
        LEFT JOIN journal_entries back ON back.org_id = entry.org_id AND back.reverses_id = entry.id
        WHERE sent.org_id = $1 AND sent.export_id = $2 AND sent.status = 'REFUSED'
          AND date_trunc('month', back.posting_date) IS DISTINCT FROM date_trunc('month', entry.posting_date)
        SQL
    end

    # Those an entry can have. What is retired and was never booked to needs no counterpart, but the profit of earlier years
    # belongs on Retained Earnings there, where nothing is ever booked here.
    def exported_accounts : Array(Account)
      booked = ids_from("SELECT account FROM account_balances WHERE org_id = $1").to_set
      chart.reject { |account| account.retired && account.code != "3020" && !account.code.in?(booked) }
    end

    def unmatched_entries(export : Export, first_day : Day) : Int64
      # Usually every account has its counterpart, and then no entry has to be looked at.
      matched = export_accounts(export)
      return 0_i64 if exported_accounts.all? { |account| matched.has_key?(account.code) }
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, Dates::WIRE.format(first_day), export.opening, export.id, as: Int64))
        #{EXPORTED}
        SELECT count(*) FROM ours WHERE #{UNMATCHED}
          AND NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.id)
        SQL
    end

    # Entries nobody asked about yet, the first ones first. One that takes back another waits until that one is there, and one with an
    # account that has no counterpart, such as an account that is new here, until somebody chose one.
    def next_exports(export : Export, first_day : Day, most : Int32) : Array(String)
      ids_from(<<-SQL, Dates::WIRE.format(first_day), export.opening, export.id, most)
        #{EXPORTED}
        SELECT ours.id FROM ours
        WHERE NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.id)
          AND NOT EXISTS (SELECT 1 FROM exported_entries sent WHERE sent.org_id = $1 AND sent.export_id = $4 AND sent.entry_id = ours.reverses_id AND sent.status <> 'SENT')
          AND NOT #{UNMATCHED}
        ORDER BY ours.number LIMIT $5
        SQL
    end

    # Those whose answer was lost before `before`, and those somebody wants to try again, by how often they were asked about.
    def unanswered_exports(export : Export, before : Time, attempts : Range(Int32, Int32?), most : Int32) : Array(String)
      ids_from(<<-SQL, export.id, before, attempts.begin, attempts.end || Int32::MAX, most)
        SELECT entry_id FROM exported_entries WHERE org_id = $1 AND export_id = $2 AND status = 'SENDING' AND (asked_at IS NULL OR asked_at < $3)
          AND attempts BETWEEN $4 AND $5
        ORDER BY asked_at NULLS FIRST, entry_id LIMIT $6
        SQL
    end

    def exported_entry(export : Export, entry_id : String) : ExportedEntry?
      rows(:exported_entries).where(export_id: export.id, entry_id: entry_id).first(as: ExportedEntry)
    end

    def save_exported_entry(export : Export, entry : ExportedEntry) : Nil
      fields = {
        status: entry.status.to_s, accounts: json(entry.accounts), outside_id: entry.outside_id, reason: entry.reason,
        asked_at: entry.asked_at, attempts: entry.attempts, round: entry.round,
      }
      if exported_entry(export, entry.entry_id)
        DATABASE.update.table(:exported_entries).set(**fields).where(org_id: org_id, export_id: export.id, entry_id: entry.entry_id).commit
      else
        DATABASE.insert.into(:exported_entries).values(**fields, org_id: org_id, export_id: export.id, entry_id: entry.entry_id).commit
      end
    end

    # Refused entries are asked about again: one, or all of them.
    def ask_again(export : Export, entry_id : String?) : Int32
      DATABASE.with_connection(&.exec(<<-SQL, org_id, export.id, entry_id)).rows_affected.to_i
        UPDATE exported_entries SET status = 'SENDING', reason = NULL, asked_at = NULL, attempts = 0, round = round + 1
        WHERE org_id = $1 AND export_id = $2 AND status = 'REFUSED' AND ($3::text IS NULL OR entry_id = $3)
        SQL
    end

    # Of several workers one sends. It says again and again that it is still there; when it stops, another may.
    def hold_export(export : Export, worker : String, lasting : Time::Span) : Bool
      now = Azu::Clock.now
      DATABASE.with_connection(&.exec(<<-SQL, org_id, export.id, worker, now, now + lasting)).rows_affected == 1
        UPDATE exports SET held_by = $3, held_until = $5 WHERE org_id = $1 AND id = $2 AND (held_by IS NULL OR held_by = $3 OR held_until < $4)
        SQL
    end

    def leave_export(export : Export, worker : String) : Nil
      DATABASE.with_connection(&.exec("UPDATE exports SET held_by = NULL, held_until = NULL WHERE org_id = $1 AND id = $2 AND held_by = $3", org_id, export.id, worker))
    end

    # The first month anything is dated, leaving out opening balances: with those, a new company there can start from nothing.
    def first_export_month : Day?
      DATABASE.with_connection(&.query_one(<<-SQL, org_id, as: Time?)).try(&.to_utc)
        SELECT date_trunc('month', min(entry.posting_date))::date FROM journal_entries entry
        LEFT JOIN journal_entries first ON first.org_id = entry.org_id AND first.id = entry.reverses_id
        WHERE entry.org_id = $1 AND entry.source_type <> 'OPENING' AND first.source_type IS DISTINCT FROM 'OPENING'
        SQL
    end
  end
end
