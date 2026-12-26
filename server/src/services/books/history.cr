module Northstar
  # Where something stands in a list with the newest first. No two things share a place, so a list can be cut anywhere,
  # and what is posted meanwhile neither hides a row nor shows one twice.
  record Books::Place, on : String, number : Int64, id : String do
    def self.parse(text : String) : Place
      on, number, id = text.split('~', 3)
      exact = on == Time.parse_utc(on, "%F").to_s("%F") && number.matches?(/\A[0-9]{1,18}\z/)
      raise ArgumentError.new if !exact || id.empty? || id.includes?('\0')
      new(on, number.to_i64, id)
    rescue IndexError | ArgumentError | Time::Format::Error
      Northstar.refuse("invalid_input", "This is not a place in the list.")
    end

    def to_s(io : IO) : Nil
      io << on << '~' << number << '~' << id
    end
  end

  # A list that goes back to the first day. `src/ledger/history.ts` in the interface cuts the same pages.
  struct Books::History
    PAGE_SIZE = 50

    getter list : Selection::List

    def self.entries(account : String?) : History
      return new(:journal, "journal_entries", {"posting_date", "number"}) unless account
      # An entry may touch an account twice, and is still one row.
      new(:journal, <<-SQL, {"posting_date", "number"}, "TRUE", account)
        (SELECT org_id, posting_date, entry_number AS number, min(entry_id) AS id FROM journal_lines
          WHERE account = $3 GROUP BY org_id, posting_date, entry_number ORDER BY posting_date DESC, entry_number DESC)
        SQL
    end

    def self.bills(paid : Bool, vendor : String? = nil) : History
      new(:bills, "bills", {"bill_date", "0::bigint"}, paid ? "NOT voided AND paid_cents + COALESCE(credited_cents, 0) = amount_cents" : "TRUE").of("vendor_id", vendor)
    end

    def self.vendor_credits(vendor : String? = nil) : History
      new(:vendor_credits, "vendor_credits", {"on_date", "0::bigint"}).of("vendor_id", vendor)
    end

    def self.deposits(customer : String? = nil) : History
      new(:deposits, "deposits", {"on_date", "0::bigint"}).of("customer_id", customer)
    end

    def self.deposit_requests(customer : String? = nil) : History
      new(:deposit_requests, "deposit_requests", {"on_date", "number"}).of("customer_id", customer)
    end

    # A draft that was thrown away never reached the ledger, so no list mentions it. Drafts stand before the invoices of
    # their day.
    def self.invoices(customer : String? = nil) : History
      new(:invoices, "invoices", {"issue_date", "COALESCE(number, 2147483647)"}, "NOT (state = 'VOID' AND number IS NULL AND reference IS NULL)").of("customer_id", customer)
    end

    def self.bank_lines : History
      new(:bank_lines, "bank_lines", {"on_date", "0::bigint"}, "match IS NOT NULL")
    end

    def initialize(@list : Selection::List, @source : String, @order : {String, String}, @condition : String = "TRUE", @argument : String? = nil)
    end

    # Only those of one vendor or customer.
    protected def of(column : String, id : String?) : History
      return self unless id
      Northstar.refuse("invalid_input", "This is nobody's id.") if id.blank? || !id.valid_encoding? || id.includes?('\0')
      History.new(@list, @source, @order, "#{@condition} AND #{column} = $3", id)
    end

    # The places of the rows after another one, and of one more when there are more than fill a page.
    def places(org_id : Int64, after : Place?) : Array(Place)
      day, number = @order
      sql = <<-SQL
        SELECT to_char(#{day}, 'YYYY-MM-DD'), (#{number})::bigint, id FROM #{@source} AS row
        WHERE org_id = $1 AND #{@condition} #{"AND #{after_condition}" if after}
        ORDER BY #{day} DESC, #{number} DESC, id COLLATE "C" DESC LIMIT $2
        SQL
      args = [org_id, (PAGE_SIZE + 1).to_i64] of Int64 | String
      @argument.try { |argument| args << argument }
      args.concat [after.on, after.number, after.id] if after
      DATABASE.with_connection(&.query_all(sql, args: args, as: {String, Int64, String})).map { |row| Place.new(*row) }
    end

    private def after_condition : String
      first = @argument ? 4 : 3
      # The day alone is what an index can start from.
      "#{@order[0]} <= $#{first}::text::date AND (#{@order[0]}, #{@order[1]}, id COLLATE \"C\") < ($#{first}::text::date, $#{first + 1}::bigint, $#{first + 2}::text)"
    end
  end
end
