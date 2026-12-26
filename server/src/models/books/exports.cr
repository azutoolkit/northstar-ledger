module Northstar
  # What goes to the accounting software beside these books, and how far it got.
  class Books
    def accounting_connection : Connection?
      connections.find { |one| one.accounting? && !one.status.disconnected? }
    end

    def export(id : String) : Export?
      Records::Export.of(org_id).where(id: id).first(as: Export)
    end

    def export_of(connection : Connection) : Export?
      return if connection.status.choosing?
      Records::Export.of(org_id).where(service: connection.service, company_id: Export.company_of(connection)).first(as: Export)
    end

    # Whether entries were meant for one part of a company there.
    def exports_to_places?(service : String, account_id : String) : Bool
      Records::Export.of(org_id).query.select(:company_id).where(service: service).all(as: String).any?(&.starts_with?("#{account_id}/"))
    end

    def save_export(export : Export) : Nil
      fields = {
        company_name: export.company_name, choices: json(export.choices), read_at: export.read_at, first_day: export.first_day,
        opening: export.opening, started_by: export.started_by, started_at: export.started_at, revision: export.revision,
      }
      if export(export.id)
        Records::Export.change(org_id).set(**fields).where(id: export.id).commit
      else
        Records::Export.add(org_id, **fields, id: export.id, service: export.service, company_id: export.company_id)
      end
    end

    # Which account there each of ours goes to.
    def export_accounts(export : Export) : Hash(String, String)
      Records::ExportAccount.of(org_id).query.select(:account, :outside_id).where(export_id: export.id).all(as: {account: String, outside_id: String?})
        .compact_map { |row| row[:outside_id].try { |id| {row[:account], id} } }.to_h
    end

    def save_export_account(export : Export, account : String, outside_id : String?) : Nil
      Records::ExportAccount.put(org_id, [{export_id: export.id, account: account, outside_id: outside_id}], by: [:export_id, :account], update: [:outside_id])
    end

    def export_counts(export : Export, first_day : Day) : ExportCounts
      Queries::Exports.counts(org_id, export, first_day)
    end

    # Those that were refused, or have been asked about for a long time without an answer. The first ones first.
    def unsent_entries(export : Export, patience : Int32, most : Int32) : Array(UnsentEntry)
      Queries::Exports.unsent(org_id, export, patience, most)
    end

    # How many somebody has to look at. What was taken back within its month is missing in no month.
    def missing_entries(export : Export) : Int32
      Queries::Exports.missing(org_id, export)
    end

    # Those an entry can have. What is retired and was never booked to needs no counterpart, but the profit of earlier years
    # belongs on Retained Earnings there, where nothing is ever booked here.
    def exported_accounts : Array(Account)
      booked = Records::AccountBalance.of(org_id).query.select(:account).all(as: String).to_set
      chart.reject { |account| account.retired && account.code != "3020" && !account.code.in?(booked) }
    end

    def unmatched_entries(export : Export, first_day : Day) : Int64
      # Usually every account has its counterpart, and then no entry has to be looked at.
      matched = export_accounts(export)
      return 0_i64 if exported_accounts.all? { |account| matched.has_key?(account.code) }
      Queries::Exports.unmatched(org_id, export, first_day)
    end

    # Entries nobody asked about yet, the first ones first. One that takes back another waits until that one is there, and one with an
    # account that has no counterpart, such as an account that is new here, until somebody chose one.
    def next_exports(export : Export, first_day : Day, most : Int32) : Array(String)
      Queries::Exports.next_ones(org_id, export, first_day, most)
    end

    # Those whose answer was lost before `before`, and those somebody wants to try again, by how often they were asked about.
    def unanswered_exports(export : Export, before : Time, attempts : Range(Int32, Int32?), most : Int32) : Array(String)
      Queries::Exports.unanswered(org_id, export, before, attempts, most)
    end

    def exported_entry(export : Export, entry_id : String) : ExportedEntry?
      Records::ExportedEntry.of(org_id).where(export_id: export.id, entry_id: entry_id).first(as: ExportedEntry)
    end

    def save_exported_entry(export : Export, entry : ExportedEntry) : Nil
      fields = {
        status: entry.status.to_s, accounts: json(entry.accounts), outside_id: entry.outside_id, reason: entry.reason,
        asked_at: entry.asked_at, attempts: entry.attempts, round: entry.round,
      }
      if exported_entry(export, entry.entry_id)
        Records::ExportedEntry.change(org_id).set(**fields).where(export_id: export.id, entry_id: entry.entry_id).commit
      else
        Records::ExportedEntry.add(org_id, **fields, export_id: export.id, entry_id: entry.entry_id)
      end
    end

    # Refused entries are asked about again: one, or all of them.
    def ask_again(export : Export, entry_id : String?) : Int32
      refused = Records::ExportedEntry.change(org_id).where(export_id: export.id, status: ExportStatus::REFUSED.to_s)
      refused = refused.where(entry_id: entry_id) if entry_id
      refused.set(status: ExportStatus::SENDING.to_s, reason: nil, asked_at: nil, attempts: 0).increment(round: 1).commit.rows_affected.to_i
    end

    # Of several workers one sends. It says again and again that it is still there; when it stops, another may.
    def hold_export(export : Export, worker : String, lasting : Time::Span) : Bool
      now = Azu::Clock.now
      free = Records::Export.change(org_id).where(id: export.id).where("(held_by IS NULL OR held_by = ? OR held_until < ?)", worker, now)
      free.set(held_by: worker, held_until: now + lasting).commit.rows_affected == 1
    end

    def leave_export(export : Export, worker : String) : Nil
      Records::Export.change(org_id).set(held_by: nil, held_until: nil).where(id: export.id, held_by: worker).commit
    end

    # The first month anything is dated, leaving out opening balances: with those, a new company there can start from nothing.
    def first_export_month : Day?
      Queries::Exports.first_month(org_id)
    end
  end
end
