module Northstar
  # Lines of the bank, by what the bank calls them, by which line takes back which, and by their words.
  module Queries::BankLinks
    extend self

    # Lines of these days that this account has no line for, and that nobody took back. They came from a statement, or
    # from another connection.
    def lines_not_at(org_id : Int64, service : String, account_id : String, first : Day, last : Day) : Array(Linkable)
      Queries.all(org_id, <<-SQL, first, last, service, account_id, as: Linkable)
        #{LINKABLE} AND NOT EXISTS (
          SELECT 1 FROM bank_links WHERE org_id = $1 AND service = $4 AND account_id = $5 AND line_id = line.id AND live
        ) ORDER BY known.on_date, line.position
        SQL
    end

    # Lines of these days that a bank sent.
    def lines_from_banks(org_id : Int64, first : Day, last : Day) : Array(Linkable)
      Queries.all(org_id, <<-SQL, first, last, as: Linkable)
        #{LINKABLE} AND EXISTS (SELECT 1 FROM bank_links WHERE org_id = $1 AND line_id = line.id) ORDER BY known.on_date, line.position
        SQL
    end

    # Those of these lines that the bank took back.
    def taken_back(org_id : Int64, ids : Array(String)) : Array(Linkable)
      Queries.all(org_id, <<-SQL, ids, as: Linkable)
        SELECT line.id, line.on_date, line.amount_cents FROM bank_lines line
        JOIN bank_lines taker ON taker.org_id = line.org_id AND taker.takes_back = line.id
        WHERE line.org_id = $1 AND line.id = ANY($2) ORDER BY line.on_date, line.position
        SQL
    end

    private LINKABLE = <<-SQL
      SELECT line.id, known.on_date, line.amount_cents FROM bank_lines line
      CROSS JOIN LATERAL (
        SELECT COALESCE((SELECT max(on_date) FROM bank_links WHERE org_id = line.org_id AND line_id = line.id), line.on_date) AS on_date
      ) known
      WHERE line.org_id = $1 AND known.on_date BETWEEN $2::date AND $3::date AND line.takes_back IS NULL
        AND NOT EXISTS (SELECT 1 FROM bank_lines taker WHERE taker.org_id = line.org_id AND taker.takes_back = line.id)
      SQL

    # As three arguments, however many there are: a first connection brings years of lines.
    def add(org_id : Int64, service : String, account_id : String, links : Array(BankLink)) : Nil
      days = links.map { |link| Dates::WIRE.format(link.on) }
      Queries.run(org_id, <<-SQL, service, account_id, links.map(&.outside_id), links.map(&.line_id), days)
        INSERT INTO bank_links (org_id, service, account_id, outside_id, line_id, on_date, live)
        SELECT $1, $2, $3, outside_id, line_id, on_date::date, TRUE FROM unnest($4::text[], $5::text[], $6::text[]) AS link (outside_id, line_id, on_date)
        ON CONFLICT (org_id, service, account_id, outside_id) DO UPDATE SET line_id = EXCLUDED.line_id, on_date = EXCLUDED.on_date, live = TRUE
        SQL
    end

    # Finds the newest line with these words, going this way, that went straight to an account.
    def habit(words : String, inward : String) : String
      <<-SQL
        SELECT id FROM bank_lines WHERE org_id = $1 AND match #>> '{how,kind}' = 'account'
          AND md5(plain_words(description)) = md5(#{words}) AND (amount_cents > 0) = #{inward}
        ORDER BY on_date DESC, id COLLATE "C" DESC LIMIT 1
        SQL
    end
  end
end
