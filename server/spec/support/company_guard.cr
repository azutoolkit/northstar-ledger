# Reads every statement the server sends while the specs run. One that reaches a company's table without naming the company
# ends the run. CQL reports what records and its builder send; the SQL in `src/queries` is read on its way.
module Northstar::Specs::CompanyGuard
  # Statements that look for a row before anybody knows whose it is, or for all companies at once. Each is a method of a
  # record, or a file in `src/queries`.
  ALLOWED = [
    /\AINSERT INTO organizations /,
    # A session, a link to choose a password with, and a customer's link. The digest says whose it is.
    /\A(SELECT .*|DELETE) FROM (access_tokens|links|customer_links) WHERE \2\.digest = \$1( LIMIT \$2)?\z/,
    # What has ended goes, whosever it was.
    /\ADELETE FROM (access_tokens|links|connection_attempts) WHERE \(?expires_at <= \$1\)?\z/,
    # The list of work, which the worker does for every company. A row is known by its number, which Redis carries.
    /\A(SELECT .* FROM|UPDATE) job_outbox .*WHERE (\(job_outbox\.done_at IS NULL\) AND \((job_outbox\.id = \$1|hand_over_at <= now\(\))\)|(job_outbox\.)?id = \$1)/,
    # Whether any company still uses an account at a service, before giving the access back.
    /\ASELECT COUNT\(\*\) FROM \(SELECT connections\..* FROM connections WHERE \(\(connections\.service = \$1\) AND \(connections\.account_id = \$2\)\) AND /,
    # Signing in begins with an address.
    /\A\s*SELECT org_id, id FROM people WHERE email = \$1 /,
  ]

  FOUND = [] of String

  def self.read(sql : String) : Nil
    return if bound?(sql) || !reaches_a_company?(sql) || ALLOWED.any?(&.matches?(sql))
    FOUND << sql unless FOUND.includes?(sql)
  end

  private def self.bound?(sql : String) : Bool
    return !sql[/\(([^)]*)\)/, 1]?.to_s.scan(/\borg_id\b/).empty? if sql.starts_with?("INSERT")
    sql.matches?(/\borg_id\s*(=|IN)\s*\(?\$\d/) || sql.matches?(/\borganizations\b.*\bid = \$\d/m)
  end

  private def self.reaches_a_company?(sql : String) : Bool
    return false unless sql.matches?(/\A\s*(SELECT|INSERT|UPDATE|DELETE|WITH)\b/)
    sql.scan(/\b(?:FROM|JOIN|UPDATE|INTO)\s+(?:LATERAL\s+)?"?([a-z_]+)/).any? { |match| COMPANY_TABLES.includes?(match[1]) }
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
