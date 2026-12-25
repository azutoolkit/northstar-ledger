module Northstar
  # What an owner has to know without looking at the export.
  module Exports::Trouble
    # Long enough to get a new certificate to NetSuite.
    NOTICE = 30.days

    # Nil when all is well.
    def self.of(books : Books) : ExportTrouble?
      connection = books.accounting_connection || return
      export = books.export_of(connection)
      refused = export ? books.missing_entries(export) : 0
      first_day = export.try(&.first_day)
      unmatched = export && first_day ? books.unmatched_entries(export, first_day) : 0_i64
      broken, ends_on = connection.status.broken?, certificate_end(books, connection)
      ExportTrouble.new(service: connection.service, refused: refused, broken: broken, ends_on: ends_on, unmatched: (unmatched if unmatched > 0)) if broken || refused > 0 || ends_on || unmatched > 0
    end

    # The day the certificate at NetSuite ends, once that is near.
    def self.certificate_end(books : Books, connection : Connection) : Day?
      ends_at = connection.renew_at if connection.service == "netsuite"
      Dates.of(ends_at) if ends_at && ends_at < books.now + NOTICE
    end
  end
end
