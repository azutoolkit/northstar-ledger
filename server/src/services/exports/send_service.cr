module Northstar
  # Brings entries to the other software, one after the other. Each is written down before it is asked for and nothing is
  # locked while a service answers, so a worker may stop anywhere: what it left is looked for there first.
  class Exports::SendService
    # What one run may do. Others wait for the worker, too.
    MOST = 50
    SPAN = 1.minute
    # A run says after each entry that it is still there. A worker that stopped is not waited for longer than this.
    HOLD = 3.minutes
    # Until then, a request whose answer was lost may still be on its way.
    LOST = 10.minutes
    # So many at once are not about the entries.
    REFUSALS_IN_A_ROW = 10

    SOON    = 5.minutes
    LONGEST = 1.day

    def initialize(@org_id : Int64, @connection : Connection)
      @worker = Random::Secure.hex(8)
      @refusals = 0
    end

    # Answers how long to wait until the next run. Nil means as long as when there is nothing to do.
    def call : Time::Span?
      export = Books.view(@org_id, &.export_of(@connection)) || return
      return unless export.first_day && hold(export)
      begin
        run(export)
      ensure
        Books.view(@org_id, &.leave_export(export, @worker))
      end
    end

    private def run(export : Export) : Time::Span?
      waiting = waiting(export)
      return if waiting.empty?
      provider, began = Connections.accounting(@org_id, @connection), Azu::Clock.now
      waiting.first(MOST).each do |entry_id|
        return 1.hour if @refusals >= REFUSALS_IN_A_ROW
        return 1.second if Azu::Clock.now - began > SPAN
        return unless hold(export)
        carry(export, entry_id, provider)
      end
      1.second if waiting.size > MOST
    rescue ex : Connections::Provider::Busy
      Outbox::Log.info { ex.message }
      (ex.pause || SOON).clamp(10.seconds, LONGEST)
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      SOON
    end

    # Lost answers first. New entries do not wait for those that are too fresh to look for.
    private def waiting(export : Export) : Array(String)
      first_day = export.first_day || return [] of String
      Books.view(@org_id) do |books|
        books.unanswered_exports(export, Azu::Clock.now - LOST, MOST) + books.next_exports(export, first_day, MOST + 1)
      end
    end

    private def hold(export : Export) : Bool
      Books.view(@org_id, &.hold_export(export, @worker, HOLD))
    end

    private def carry(export : Export, entry_id : String, provider : Connections::AccountingProvider) : Nil
      entry, sending = write_down(export, entry_id) || return
      mark = ExportMark.new(export.id, entry.number, sending.round)
      # The first time, nobody can have sent it.
      outside_id = provider.find(mark) if sending.attempts > 1 || sending.round > 1
      outside_id ||= provider.send(entry, sending.accounts, mark)
      settle(export, sending.copy_with(status: ExportStatus::SENT, outside_id: outside_id, reason: nil, asked_at: Azu::Clock.now))
      @refusals = 0
    rescue ex : Connections::AccountingProvider::Refused
      sending.try { |known| settle(export, known.copy_with(status: ExportStatus::REFUSED, reason: ex.message)) }
      @refusals += 1
    rescue ex : Connections::Provider::Busy | Connections::Provider::Locked
      # It was not taken for sure, so it need not wait. As a request of its own, no service answers it with what it said now.
      sending.try { |known| settle(export, known.copy_with(asked_at: nil, round: known.round + 1)) }
      raise ex
    rescue ex : Connections::Provider::Silent
      sending.try { |known| settle(export, known.copy_with(reason: "#{Connections::NAMES[export.service]} did not answer. Northstar asks again by itself.")) }
      raise ex
    end

    # Nil when there is nothing to do about it any more, or not yet.
    private def write_down(export : Export, entry_id : String) : {JournalEntry, ExportedEntry}?
      Books.change(@org_id) do |books|
        next unless books.connection(export.service).try(&.live?)
        entry = books.entry(entry_id) || next
        known = books.exported_entry(export, entry_id)
        next if known && !known.status.sending?
        original = entry.reverses_id.try { |id| books.exported_entry(export, id) }
        next if original && !original.status.sent?
        # What takes back another goes where that one went, whatever was chosen since.
        accounts = original.try(&.accounts) || chosen(books, export, entry)
        sending = ExportedEntry.new(
          entry_id: entry_id, status: ExportStatus::SENDING, accounts: accounts, outside_id: nil, reason: known.try(&.reason),
          asked_at: Azu::Clock.now, attempts: (known.try(&.attempts) || 0) + 1, round: known.try(&.round) || 1,
        )
        books.save_exported_entry(export, sending)
        {entry, sending}
      end
    end

    private def chosen(books : Books, export : Export, entry : JournalEntry) : Hash(String, String)
      ours = entry.lines.map(&.account).to_set
      books.export_accounts(export).select { |account, _| ours.includes?(account) }
    end

    # Written also when somebody disconnected meanwhile, or it would be there and nobody would know.
    private def settle(export : Export, entry : ExportedEntry) : Nil
      Books.change(@org_id) do |books|
        known = books.exported_entry(export, entry.entry_id)
        next Outbox::Log.error { "Entry #{entry.entry_id} of organization #{@org_id} was sent twice: #{known.outside_id} and #{entry.outside_id}" } if known && known.status.sent?
        books.save_exported_entry(export, entry)
      end
    end
  end
end
