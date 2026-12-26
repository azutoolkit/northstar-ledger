require "./spec_helper"

# The records are written by hand next to `db/schema.cr`, and they are the only way to the tables.
module Northstar::Specs
  POSTED = [Records::JournalEntry, Records::JournalLine, Records::Command, Records::PaymentRelease, Records::VendorTaxChange, Records::VendorTaxFile]

  # `Queries` is the one way for SQL, and PostgreSQL itself is asked in `src/db`.
  private def self.sources : Hash(String, String)
    files = Dir["src/**/*.cr"].reject { |path| path.starts_with?("src/db/") || path == "src/queries/queries.cr" || path.starts_with?("src/models/records/") }
    files.to_h { |path| {path, File.read(path).lines.reject(&.lstrip.starts_with?("#")).join("\n")} }
  end

  # What a record's own file and the concerns it names add to CQL's ways.
  private def self.ways(record : String) : String
    text = File.read("src/models/records/#{record.underscore}.cr")
    concerns = text.scan(/^require "\.\/(concerns\/\w+)"/m).map { |match| File.read("src/models/records/#{match[1]}.cr") }
    text + concerns.join
  end

  # What a record and its declared table say differently. CQL keeps a key of one column itself.
  private def self.wrong_columns(record : T.class) : Array(String) forall T
    declared = DATABASE.tables[record.table].columns.values.reject { |column| record.primary_key_columns == [column.name] }
    declared.map { |column| "#{column.name} #{column.model_type}#{"?" if column.null?}" } - written(record)
  end

  private def self.written(record : T.class) : Array(String) forall T
    {% begin %}
      [ {% for ivar in T.instance_vars %} "{{ ivar.name }} {{ ivar.type.nilable? ? (ivar.type.union_types.reject(&.==(Nil)).first.stringify + "?").id : ivar.type }}", {% end %} ] of String
    {% end %}
  end

  describe "A record" do
    it "exists for every table" do
      tables = [] of Symbol
      {% for name in Records.constants %}
        {% type = Records.constant(name) %}
        {% if type.is_a?(TypeNode) && type.class? %} tables << Records::{{ name }}.table {% end %}
      {% end %}
      tables.sort_by(&.to_s).should eq DATABASE.tables.keys.sort_by!(&.to_s)
    end

    it "has the columns of its table" do
      {% for name in Records.constants %}
        {% type = Records.constant(name) %}
        {% if type.is_a?(TypeNode) && type.class? %}
          wrong_columns(Records::{{ name }}).should be_empty
        {% end %}
      {% end %}
    end

    it "is reached through its company" do
      sources.each do |path, text|
        text.scan(/\bRecords::([A-Z]\w+|{{[^}]*}})\s*\.(\w+[?!]?)/) do |match|
          next if match[2].in?("of", "add", "among", "add_all", "add_new", "put", "change", "remove", "table")
          # A record is found by its whole key. Where that is one column, it does not name the company.
          next if match[0].ends_with?(".find") && match.post_match.starts_with?("({org_id, ")
          next if match[1][0].ascii_uppercase? && ways(match[1]).includes?("def self.#{match[2]}")
          fail "#{path} calls Records::#{match[1]}.#{match[2]}, which does not ask for a company"
        end
        text.matches?(/\.(unscope|rewhere|or)\(/).should be_false, "#{path} lets go of a condition"
      end
    end
  end

  describe "SQL" do
    it "goes through Queries, in src/queries" do
      sources.each do |path, text|
        text = text.gsub(%(DATABASE.with_connection(&.scalar("SELECT 1"))), "") if path == "src/northstar.cr"
        text.matches?(/\bDATABASE\.(query|insert|update|delete|with_connection|exec)\b|\bCQL::(Query|Insert|Update|Delete)\.new|\.connection\.(exec|query|scalar)/).should be_false, "#{path} goes past the records"
        text.matches?(/\bQueries\.(all|one|any|run|each|across)/).should be_false, "#{path} has SQL of its own" unless path.starts_with?("src/queries/")
      end
    end

    it "names the company in every statement, but for signing in and the list of work" do
      Dir["src/queries/**/*.cr"].each do |path|
        text = File.read(path)
        text.scan(/\bQueries\.(?:all|one|any|run|each)\??\([^\n]*<<-SQL[^\n]*\n(.*?)\n\s*SQL\n/m) do |match|
          # A shared beginning may name it.
          (match[1].includes?("$1") || match[1].includes?("\#{")).should be_true, "#{path}: #{match[1]}"
        end
        text.includes?("Queries.across_").should be_false, path unless path.in?("src/queries/sign_in.cr", "src/queries/work.cr")
      end
    end
  end

  describe "The check of every statement" do
    it "asks for the company of every table" do
      [
        "SELECT name FROM bills WHERE org_id = $1 AND id = $2",
        "SELECT v.name FROM bills b JOIN vendors v ON v.org_id = b.org_id AND v.id = b.vendor_id WHERE b.org_id = $1",
        "SELECT v.name FROM bills b JOIN vendors v ON (v.org_id, v.id) = (b.org_id, b.vendor_id) WHERE b.org_id = $1 AND (b.voided OR b.id = $2)",
        "UPDATE organizations SET name = $1 WHERE id = $2",
      ].each { |sql| CompanyGuard.bound?(sql).should be_true, sql }
      [
        "SELECT v.name FROM bills b JOIN vendors v ON v.id = b.vendor_id WHERE b.org_id = $1",
        "SELECT name FROM bills WHERE org_id = $1 AND state = $2 OR id = $3",
        "SELECT name FROM bills WHERE org_id = $1 AND vendor_id IN (SELECT id FROM vendors)",
        "UPDATE bills SET org_id = $1 WHERE id = $2",
        "SELECT i.id FROM invoices i JOIN organizations o ON o.id = i.org_id WHERE i.id = $1",
        "INSERT INTO bills (org_id, id) SELECT $1, id FROM bills WHERE id = $2",
        "INSERT INTO bills (id) VALUES ($1)",
      ].each { |sql| CompanyGuard.bound?(sql).should be_false, sql }
    end
  end

  describe "What was posted" do
    it "cannot be changed or removed through its record" do
      org_id = Company.new.org_id
      one = {:org_id => org_id.as(DB::Any)} of Symbol => DB::Any
      POSTED.each do |record|
        only_grows { record.update_all(one) }
        only_grows { record.update_by(one, one) }
        only_grows { record.delete_all }
        only_grows { record.upsert_all([one], on_conflict: :org_id) }
        only_grows { record.on(DATABASE) }
      end
      key = {org_id, Records::JournalEntry.of(org_id).query.select(:id).limit(1).first(as: String).as(String)}
      only_grows { Records::JournalEntry.update!(key, description: "Another") }
      only_grows { Records::JournalEntry.delete!(key) }
      only_grows { Records::JournalEntry.delete_by!(org_id: org_id) }
      expect_raises(CQL::Error, "kept by a trigger") { Records::AccountBalance.add(org_id, account: "1010", balance_cents: 1_i64) }
      expect_raises(CQL::Error, "kept by a trigger") { Records::AccountBalance.create!(one) }
    end
  end

  private def self.only_grows(&) : Nil
    expect_raises(CQL::Error, "only grows") { yield }
  end
end
