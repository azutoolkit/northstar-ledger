module Northstar
  # The newest few of everything that mentions a text. The same as `src/ledger/search.ts` in the interface.
  module Books::Search
    extend self

    SHORTEST      =   2
    LONGEST       = 200
    MOST_PER_LIST =   6

    # A condition is given the words it looks at, so what is typed is never part of a pattern or a statement.
    QUERIES = {
      Selection::List::Proposals => {"proposals row JOIN vendors party ON (party.org_id, party.id) = (row.org_id, row.vendor_id)",
                                     "row.status = 'PENDING'", {"party.name", "row.bill_number"}, "row.bill_date DESC"},
      Selection::List::Bills => {"bills row JOIN vendors party ON (party.org_id, party.id) = (row.org_id, row.vendor_id)",
                                 "TRUE", {"party.name", "row.number"}, "row.bill_date DESC"},
      Selection::List::VendorCredits => {"vendor_credits row JOIN vendors party ON (party.org_id, party.id) = (row.org_id, row.vendor_id)",
                                         "TRUE", {"party.name", "row.number"}, "row.on_date DESC"},
      Selection::List::Invoices => {"invoices row JOIN customers party ON (party.org_id, party.id) = (row.org_id, row.customer_id)",
                                    "NOT (row.state = 'VOID' AND row.number IS NULL AND row.reference IS NULL)", {"party.name", "COALESCE('Invoice ' || row.reference, 'Invoice ' || row.number, 'Draft invoice')"},
                                    "row.issue_date DESC, COALESCE(row.number, 2147483647) DESC"},
      Selection::List::BankLines => {"bank_lines row", "TRUE", {"row.description", "to_char(abs(row.amount_cents) / 100.0, 'FM999,999,999,999,999,990.00')"},
                                     "row.on_date DESC"},
      # The document of the others is found by the same words.
      Selection::List::Journal => {"journal_entries row", "row.source_type NOT IN ('BILL', 'INVOICE', 'SETTLEMENT', 'BANK', 'VENDOR_CREDIT')",
                                   {"row.description", "row.number::text"}, "row.posting_date DESC, row.number DESC"},
    }

    def find(org_id : Int64, text : String, into selection : Selection) : Nil
      wanted = text.scrub.delete('\0').strip.downcase
      return unless SHORTEST <= wanted.size <= LONGEST
      QUERIES.each do |list, (from, condition, fields, order)|
        sql = <<-SQL
          SELECT row.id FROM #{from} WHERE row.org_id = $1 AND #{condition} AND (#{fields.map { |field| "strpos(lower(#{field}), $2) > 0" }.join(" OR ")})
          ORDER BY #{order}, row.id COLLATE "C" DESC LIMIT #{MOST_PER_LIST}
          SQL
        selection.chosen[list].concat DATABASE.with_connection(&.query_all(sql, org_id, wanted, as: String))
      end
    end
  end
end
