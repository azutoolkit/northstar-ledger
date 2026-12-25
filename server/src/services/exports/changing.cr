module Northstar
  # What the commands about an export share.
  module Exports::Changing
    private def export : Export
      connection = @books.accounting_connection
      connection.try { |found| @books.export_of(found) } || Northstar.refuse("wrong_state", "No accounting software is connected.")
    end

    # Somebody else may have changed it since it was shown.
    private def export(revision : Int32) : Export
      export.tap { |found| Northstar.refuse("stale", "This changed while you were looking. Review it again.") if found.revision != revision }
    end

    private def save(changed : Export) : Exports::ChangeResponse
      changed = changed.copy_with(revision: changed.revision + 1)
      @books.save_export(changed)
      Exports::ChangeResponse.new(revision: changed.revision)
    end
  end
end
