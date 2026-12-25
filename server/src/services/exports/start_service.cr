require "./changing"

module Northstar
  # Lets entries go out from a month on. Once they do, the month can only become an earlier one, because nothing that was sent is taken back.
  class Exports::StartService
    include CommandService
    include Exports::Changing

    def call(first_day : Day, opening : Bool, revision : Int32) : Exports::ChangeResponse
      found = export(revision)
      check_accounts(found)
      check_month(found, first_day)
      check_opening(found, first_day, opening)
      started = found.copy_with(first_day: first_day, opening: opening)
      started = started.copy_with(started_by: @actor_id, started_at: @now) unless found.started_at
      Outbox.hurry(@books.org_id, EntryExport::KIND)
      save(started)
    end

    private def check_accounts(export : Export) : Nil
      matched = @books.export_accounts(export)
      missing = @books.exported_accounts.reject { |account| export.choice(matched[account.code]?).try(&.fits?(account)) }
      return if missing.empty?
      Northstar.refuse("wrong_state", "Choose an account for #{missing.first.name}#{" and #{missing.size - 1} more" if missing.size > 1} first.")
    end

    private def check_month(export : Export, first_day : Day) : Nil
      Northstar.refuse("invalid_input", "Choose one of the months in the list.") unless Exports::Months.list(@books).includes?(first_day)
      began = export.first_day || return
      Northstar.refuse("wrong_state", "Entries from #{began.to_s("%B %Y")} on were sent already. Only an earlier month can be chosen.") if first_day > began
    end

    # They hold everything before the first month, so they belong with that one only.
    private def check_opening(export : Export, first_day : Day, opening : Bool) : Nil
      Northstar.refuse("wrong_state", "The opening balances were sent already.") if export.opening && !opening
      return unless opening
      Northstar.refuse("wrong_state", "There are no opening balances.") unless @books.opening
      return if first_day == Exports::Months.first(@books)
      Northstar.refuse("invalid_input", "Opening balances can only go along when the export begins with the first month.")
    end
  end
end
