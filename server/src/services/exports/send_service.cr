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
    # So many at once are not about the entries, so there is a pause.
    REFUSALS_IN_A_ROW = 25
    SILENCES_IN_A_ROW =  2
    # What was asked about so often comes after everything new.
    STUBBORN = 6

    SOON    = 5.minutes
    LONGEST = 1.day

    def initialize(@org_id : Int64, @connection : Connection)
      @worker = Random::Secure.hex(8)
      @refusals = 0
      @silences = 0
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
      provider, began, quiet = Connections.accounting(@org_id, @connection), Azu::Clock.now, false
      waiting.first(MOST).each do |entry_id|
        return SOON if @refusals >= REFUSALS_IN_A_ROW
        return 1.second if Azu::Clock.now - began > SPAN
        return unless hold(export)
        carry(export, entry_id, provider) && (quiet = true)
      end
      return 1.second if waiting.size > MOST
      SOON if quiet
    rescue ex : Connections::Provider::Busy
      Outbox::Log.info { ex.message }
      (ex.pause || SOON).clamp(10.seconds, LONGEST)
    rescue ex : Connections::Provider::Silent
      Outbox::Log.warn { ex.message }
      SOON
    end

    # Lost answers first. New entries do not wait for those that are too fresh to look for, or that never get an answer.
    private def waiting(export : Export) : Array(String)
      first_day = export.first_day || return [] of String
      Books.view(@org_id) do |books|
        lost = Azu::Clock.now - LOST
        books.unanswered_exports(export, lost, 0..STUBBORN - 1, MOST) + books.next_exports(export, first_day, MOST + 1) +
          books.unanswered_exports(export, lost, STUBBORN..nil, MOST)
      end
    end

    private def hold(export : Export) : Bool
      Books.view(@org_id, &.hold_export(export, @worker, HOLD))
    end

    # Answers whether the service was silent about it.
    private def carry(export : Export, entry_id : String, provider : Connections::AccountingProvider) : Bool
      entry, sending, before = write_down(export, entry_id) || return false
      mark = ExportMark.new(export.id, entry.number, sending.round)
      # The first time, nobody can have sent it.
      outside_id = look(export, provider, mark, sending, before) if before
      outside_id ||= send(export, provider, entry, sending, mark)
      settle(export, sending.copy_with(status: ExportStatus::SENT, outside_id: outside_id, reason: nil, asked_at: Azu::Clock.now))
      @refusals = @silences = 0
      false
    rescue ex : Connections::AccountingProvider::Refused
      sending.try { |known| settle(export, known.copy_with(status: ExportStatus::REFUSED, reason: reason(ex, entry))) }
      @refusals += 1
      @silences = 0
      false
    rescue ex : Connections::Provider::Busy
      # That is a kind of silence, too, but it is over at a known time.
      raise ex
    rescue ex : Connections::Provider::Silent
      sending.try { |known| settle(export, known.copy_with(reason: "#{Connections::NAMES[export.service]} did not answer. Northstar asks again by itself.")) }
      # Once may be about this entry. More often, it is about the service.
      @silences += 1
      raise ex if @silences >= SILENCES_IN_A_ROW
      Outbox::Log.warn { ex.message }
      true
    end

    # Whether it is there already. As long as nobody knows, it stays as it was: it may be there.
    private def look(export : Export, provider : Connections::AccountingProvider, mark : ExportMark, sending : ExportedEntry, before : ExportedEntry) : String?
      provider.find(mark)
    rescue ex : Connections::AccountingProvider::Refused
      raise Connections::Provider::Silent.new("#{Connections::NAMES[export.service]} does not say whether an entry is there: #{ex.message}")
    rescue ex : Connections::Provider::Busy | Connections::Provider::Locked
      settle(export, sending.copy_with(asked_at: before.asked_at))
      raise ex
    end

    private def send(export : Export, provider : Connections::AccountingProvider, entry : JournalEntry, sending : ExportedEntry, mark : ExportMark) : String
      provider.send(entry, sending.accounts, mark)
    rescue ex : Connections::Provider::Busy | Connections::Provider::Locked
      # It was not taken for sure, so it need not wait. As a request of its own, no service answers it with what it said now.
      settle(export, sending.copy_with(asked_at: nil, round: sending.round + 1))
      raise ex
    end

    private def reason(refusal : Connections::AccountingProvider::Refused, entry : JournalEntry?) : String?
      return refusal.message unless entry.try(&.reverses_id)
      "#{refusal.message} It takes back another entry, so it can only go to the accounts that one went to."
    end

    # Nil when there is nothing to do about it any more, or not yet. Otherwise also how far it was before.
    private def write_down(export : Export, entry_id : String) : {JournalEntry, ExportedEntry, ExportedEntry?}?
      Books.change(@org_id) do |books|
        next unless same_connection?(books)
        entry = books.entry(entry_id) || next
        known = books.exported_entry(export, entry_id)
        next if known && !known.status.sending?
        original = entry.reverses_id.try { |id| books.exported_entry(export, id) }
        next if original && !original.status.sent?
        sending = ExportedEntry.new(
          entry_id: entry_id, status: ExportStatus::SENDING, accounts: accounts(books, export, entry, known, original), outside_id: nil,
          reason: known.try(&.reason), asked_at: Azu::Clock.now, attempts: (known.try(&.attempts) || 0) + 1, round: known.try(&.round) || 1,
        )
        books.save_exported_entry(export, sending)
        {entry, sending, known}
      end
    end

    # Somebody may have disconnected meanwhile, and connected another company.
    private def same_connection?(books : Books) : Bool
      now = books.connection(@connection.service)
      !now.nil? && now.live? && now.connected_at == @connection.connected_at
    end

    # What may be there already went to the accounts of that time. An entry and the one that takes it back go to the same,
    # whichever goes first and whatever was chosen since.
    private def accounts(books : Books, export : Export, entry : JournalEntry, known : ExportedEntry?, original : ExportedEntry?) : Hash(String, String)
      return known.accounts if known && known.asked_at
      other = original || books.reversal_of(entry.id).try { |back| books.exported_entry(export, back.id) }
      return other.accounts if other && !other.status.refused?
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
