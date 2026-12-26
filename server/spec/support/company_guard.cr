# Reads every statement the server sends while the specs run. One that reaches a company's table without naming the company
# ends the run. CQL reports what records and its builder send; the SQL in `src/queries` is read on its way.
module Northstar::Specs::CompanyGuard
  # Statements that look for a row before anybody knows whose it is, or for all companies at once. Each is a method of a
  # record, or in `src/queries`.
  ALLOWED = [
    /\AINSERT INTO organizations /,
    # A session, a link to choose a password with, and a customer's link. The digest says whose it is.
    /\A(SELECT .*|DELETE) FROM (access_tokens|links|customer_links) WHERE \2\.digest = \$1( LIMIT \$2)?\z/,
    # What has ended goes, whosever it was.
    /\ADELETE FROM (access_tokens|links|connection_attempts) WHERE expires_at <= \$1\z/,
    # The list of work, which the worker does for every company. A row is known by its number, which Redis carries.
    /\ASELECT [^()]* FROM job_outbox WHERE \(job_outbox\.done_at IS NULL\) AND \((job_outbox\.id = \$1|hand_over_at <= now\(\))\)( ORDER BY job_outbox\.id ASC)? LIMIT \$\d( FOR UPDATE SKIP LOCKED)?\z/,
    /\ASELECT [^()]* FROM job_outbox WHERE job_outbox\.id = \$1 LIMIT \$2\z/,
    /\AUPDATE job_outbox SET (?!.*\bWHERE\b.*\bWHERE\b).* WHERE id = \$1\z/,
    # Whether any company still uses an account at a service, before giving the access back.
    /\ASELECT COUNT\(\*\) FROM \(SELECT [^()]* FROM connections WHERE \(\(connections\.service = \$1\) AND \(connections\.account_id = \$2\)\) AND \(status <> ''\) LIMIT \$3\) AS counted_rows\z/,
    # Signing in begins with an address, and an address may be somebody's in another company already.
    /\ASELECT org_id, id FROM people WHERE email = \$1 AND kind = '' AND left_at IS NULL ORDER BY [^()]* LIMIT 1\z/,
    /\ASELECT 1 FROM people JOIN people other ON other\.email = people\.email AND [^()]* WHERE people\.org_id = \$1 AND people\.id = \$2 AND people\.joined_at IS NULL LIMIT 1\z/,
    # The daily work, for everybody.
    /\AINSERT INTO job_outbox \(org_id, kind, key, input\) SELECT id, \$1, \$2, '' FROM organizations WHERE fixed_now IS NULL ON CONFLICT DO NOTHING\z/,
    # The entries of an account are grouped for each company, and the page around them picks one.
    /FROM \( ?SELECT org_id, posting_date, entry_number AS number, min\(entry_id\) AS id FROM journal_lines WHERE account = \$3 GROUP BY org_id, [^()]*\) AS row WHERE org_id = \$1 AND /,
  ]

  FOUND = [] of String

  def self.read(sql : String) : Nil
    return unless sql.matches?(/\A\s*(SELECT|INSERT|UPDATE|DELETE|WITH)\b/)
    # What a text says is nothing to look at.
    plain = sql.gsub(/'(?:[^']|'')*'/, "''").gsub(/\s+/, " ").strip
    return if bound?(plain) || ALLOWED.any?(&.matches?(plain))
    FOUND << sql unless FOUND.includes?(sql)
  end

  # Whether each SELECT, and the statement around them, names the company once for each table of a company it reads. A table
  # is tied to $n, or to the company of another table.
  def self.bound?(plain : String) : Bool
    parts = [] of String
    # The innermost parentheses first. One with a statement is a part of its own; an OR in any other is held in by it.
    while match = plain.match(/\(([^()]*)\)/)
      inside = match[1]
      statement = inside.matches?(/\A\s*(SELECT|INSERT|UPDATE|DELETE|WITH)\b/)
      parts << inside if statement
      plain = plain.sub(match[0], statement ? "<part>" : "<<#{inside.gsub(/\bOR\b/, "or")}>>")
    end
    (parts << plain).flat_map(&.split(/\b(?:UNION(?: ALL)?|EXCEPT)\b/)).all? { |part| part_bound?(part) }
  end

  private def self.part_bound?(part : String) : Bool
    if insert = part.match(/\bINSERT INTO (\w+) ?<<([^>]*)>>/)
      return false if COMPANY_TABLES.includes?(insert[1]) && !insert[2].matches?(/\borg_id\b/)
      part = insert.post_match
    end
    # What an UPDATE sets says nothing about which rows.
    part = part.sub(/\bSET\b.*?(?=\b(WHERE|FROM)\b|\z)/, "") if part.lstrip.starts_with?("UPDATE")
    tables = part.scan(/\b(?:FROM|JOIN|UPDATE|USING)\s+"?([a-z_]+)/).map(&.[1]).select { |name| COMPANY_TABLES.includes?(name) }
    return true if tables.empty?
    ties(part, tables) >= tables.size && !part.partition("WHERE").last.matches?(/\bOR\b/)
  end

  private def self.ties(part : String, tables : Array(String)) : Int32
    ties = part.scan(/\borg_id (?:=|IN) (?:<<)?(?:\$\d|\w+\.org_id|org_id|\w+\.id\b)/).size
    ties += part.scan(/org_id,[^>]*>> (?:=|IN) (?:ANY )?(?:<<(?:\w+\.)?org_id| ?<part>)/).size
    ties += part.scan(/USING ?<<org_id/).size
    ties += part.scan(/(?<![.\w])(?:organizations\.)?id = \$\d/).size if tables == ["organizations"]
    ties
  end

  COMPANY_TABLES = DATABASE.tables.compact_map { |name, table| name.to_s if name == :organizations || table.columns.has_key?(:org_id) }.to_set

  # Migrations move the rows of all companies, so this begins after them.
  def self.begin : Nil
    CQL::Telemetry.subscribe("company guard") { |event| read(event.sql) }
  end

  Spec.after_suite do
    unless FOUND.empty?
      STDERR.puts "\nThese statements do not say which company they are for:\n\n#{FOUND.join("\n\n")}"
      exit 1
    end
  end
end

module Northstar::Queries
  # As in `src/queries/queries.cr`, and read first.
  {% for name in %w[all one one?] %}
    def {{ name.id }}(org_id : Int64, sql : String, *args, as type)
      Specs::CompanyGuard.read(sql)
      previous_def
    end
  {% end %}

  {% for name in %w[across_all across_one across_one?] %}
    def {{ name.id }}(sql : String, *args, as type)
      Specs::CompanyGuard.read(sql)
      previous_def
    end
  {% end %}

  def across_run(sql : String, *args) : Int64
    Specs::CompanyGuard.read(sql)
    previous_def
  end

  def all(org_id : Int64, sql : String, *, args : Array, as type)
    Specs::CompanyGuard.read(sql)
    previous_def
  end

  def each(org_id : Int64, sql : String, *args, & : DB::ResultSet ->) : Nil
    Specs::CompanyGuard.read(sql)
    previous_def { |row| yield row }
  end

  def run(org_id : Int64, sql : String, *args) : Int64
    Specs::CompanyGuard.read(sql)
    previous_def
  end
end
