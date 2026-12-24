module Northstar
  # Which line is which at a bank. A bank has a name for each line, and another one once it is connected again.
  class Books
    def bank_links(service : String, account_id : String, outside_ids : Array(String)) : Array(BankLink)
      sql = "SELECT outside_id, line_id, on_date, live FROM bank_links WHERE org_id = $1 AND service = $2 AND account_id = $3 AND live AND outside_id = ANY($4)"
      DATABASE.with_connection(&.query_all(sql, org_id, service, account_id, outside_ids, as: BankLink))
    end

    def save_bank_link(service : String, account_id : String, link : BankLink) : Nil
      DATABASE.with_connection(&.exec(<<-SQL, org_id, service, account_id, link.outside_id, link.line_id, link.on, link.live))
        INSERT INTO bank_links (org_id, service, account_id, outside_id, line_id, on_date, live) VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (org_id, service, account_id, outside_id) DO UPDATE SET line_id = EXCLUDED.line_id, on_date = EXCLUDED.on_date, live = EXCLUDED.live
        SQL
    end

    # Lines of these days that this account has no line for, and that nobody took back. They came from a statement, or
    # from another connection.
    def lines_not_at(service : String, account_id : String, first : Day, last : Day) : Array(Linkable)
      DATABASE.with_connection(&.query_all(<<-SQL, org_id, first, last, service, account_id, as: Linkable))
        #{LINKABLE} AND NOT EXISTS (
          SELECT 1 FROM bank_links WHERE org_id = $1 AND service = $4 AND account_id = $5 AND line_id = line.id AND live
        ) ORDER BY known.on_date, line.position
        SQL
    end

    # Lines of these days that a bank sent.
    def lines_from_banks(first : Day, last : Day) : Array(Linkable)
      DATABASE.with_connection(&.query_all(<<-SQL, org_id, first, last, as: Linkable))
        #{LINKABLE} AND EXISTS (SELECT 1 FROM bank_links WHERE org_id = $1 AND line_id = line.id) ORDER BY known.on_date, line.position
        SQL
    end

    # Those of these lines that the bank took back.
    def taken_back(ids : Array(String)) : Array(Linkable)
      DATABASE.with_connection(&.query_all(<<-SQL, org_id, ids, as: Linkable))
        SELECT line.id, line.on_date, line.amount_cents FROM bank_lines line
        JOIN bank_lines taker ON taker.org_id = line.org_id AND taker.takes_back = line.id
        WHERE line.org_id = $1 AND line.id = ANY($2) ORDER BY line.on_date, line.position
        SQL
    end

    LINKABLE = <<-SQL
      SELECT line.id, known.on_date, line.amount_cents FROM bank_lines line
      CROSS JOIN LATERAL (
        SELECT COALESCE((SELECT max(on_date) FROM bank_links WHERE org_id = line.org_id AND line_id = line.id), line.on_date) AS on_date
      ) known
      WHERE line.org_id = $1 AND known.on_date BETWEEN $2::date AND $3::date AND line.takes_back IS NULL
        AND NOT EXISTS (SELECT 1 FROM bank_lines taker WHERE taker.org_id = line.org_id AND taker.takes_back = line.id)
      SQL

    # For lines that were added just now.
    def add_bank_links(service : String, account_id : String, links : Array(BankLink)) : Nil
      return if links.empty?
      DATABASE.with_connection(&.exec(<<-SQL, org_id, service, account_id, links.map(&.outside_id), links.map(&.line_id), links.map { |link| Dates::WIRE.format(link.on) }))
        INSERT INTO bank_links (org_id, service, account_id, outside_id, line_id, on_date, live)
        SELECT $1, $2, $3, outside_id, line_id, on_date::date, TRUE FROM unnest($4::text[], $5::text[], $6::text[]) AS link (outside_id, line_id, on_date)
        ON CONFLICT (org_id, service, account_id, outside_id) DO UPDATE SET line_id = EXCLUDED.line_id, on_date = EXCLUDED.on_date, live = TRUE
        SQL
    end

    def first_line_on : Day?
      rows(:bank_lines).select(:on_date).order(on_date: :asc).limit(1).first(as: Time)
    end

    # The last day anything reached the books from a bank or a statement.
    def last_line_on : Day?
      rows(:bank_lines).select(:on_date).order(on_date: :desc).limit(1).first(as: Time)
    end
  end
end
