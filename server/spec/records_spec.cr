require "./spec_helper"

# The records are written by hand next to `db/schema.cr`, and they are the only way to the tables.
module Northstar::Specs
  POSTED = [Records::JournalEntry, Records::JournalLine, Records::Command, Records::PaymentRelease, Records::VendorTaxChange, Records::VendorTaxFile]

  # Not converted yet.
  STILL = %w[
    src/jobs/daily.cr
    src/jobs/letting_go.cr
    src/jobs/mailing.cr
    src/jobs/outbox.cr
    src/jobs/plaid_transfers.cr
    src/main.cr
    src/models/books.cr
    src/models/books/accounts.cr
    src/models/books/bank_files.cr
    src/models/books/bank_lines.cr
    src/models/books/bank_links.cr
    src/models/books/bills.cr
    src/models/books/certificates.cr
    src/models/books/checkouts.cr
    src/models/books/clearing.cr
    src/models/books/company.cr
    src/models/books/connections.cr
    src/models/books/customers.cr
    src/models/books/deposit_requests.cr
    src/models/books/deposits.cr
    src/models/books/exports.cr
    src/models/books/invoices.cr
    src/models/books/journal.cr
    src/models/books/openings.cr
    src/models/books/payment_runs.cr
    src/models/books/payouts.cr
    src/models/books/people.cr
    src/models/books/periods.cr
    src/models/books/plaid_money.cr
    src/models/books/proposals.cr
    src/models/books/receipts.cr
    src/models/books/repeating_invoices.cr
    src/models/books/sent_documents.cr
    src/models/books/vendor_accounts.cr
    src/models/books/vendor_credits.cr
    src/models/books/vendor_tax.cr
    src/models/books/vendors.cr
    src/models/incoming_documents.cr
    src/models/sales_documents/files.cr
    src/services/books/activity.cr
    src/services/books/aging.cr
    src/services/books/check_service.cr
    src/services/books/customer_account.cr
    src/services/books/history.cr
    src/services/books/search.cr
    src/services/books/selection.cr
    src/services/books/snapshot_reader.cr
    src/services/books/totals.cr
    src/services/books/vendor_paid.cr
    src/services/companies.cr
    src/services/companies/create_service.cr
    src/services/companies/update_service.cr
    src/services/connections.cr
    src/services/connections/begin_service.cr
    src/services/connections/finish_service.cr
    src/services/connections/fresh_keys.cr
    src/services/entries/file_service.cr
    src/services/links/show_service.cr
    src/services/links/use_service.cr
    src/services/passwords/update_service.cr
    src/services/people/destroy_service.cr
    src/services/people/update_service.cr
    src/services/private_links.cr
    src/services/profiles/update_service.cr
    src/services/samples/create_service.cr
    src/services/security/access.cr
    src/services/security/accounts.cr
    src/services/security/attempts.cr
    src/services/security/links.cr
    src/services/two_steps/check_service.cr
    src/services/two_steps/create_service.cr
    src/services/two_steps/destroy_service.cr
  ]

  # `src/queries` has its own helper, and PostgreSQL itself is asked in `src/db`.
  private def self.sources : Hash(String, String)
    files = Dir["src/**/*.cr"].reject { |path| path.starts_with?("src/db/") || path.starts_with?("src/queries/") || path.starts_with?("src/models/records/") }
    (files - STILL).to_h { |path| {path, File.read(path).lines.reject(&.lstrip.starts_with?("#")).join("\n")} }
  end

  # What a record and its declared table say differently. CQL keeps a key of one column itself.
  private def self.wrong_columns(record : T.class) : Array(String) forall T
    declared = DATABASE.tables[record.table].columns.values.reject { |column| record.primary_key_columns == [column.name] }
    declared.map { |column| "#{column.name} #{column.model_type}#{"?" if column.null?}" } - written(record)
  end

  private def self.written(record : T.class) : Array(String) forall T
    {% begin %}
      [ {% for ivar in T.instance_vars %} "{{ivar.name}} {{ivar.type.nilable? ? (ivar.type.union_types.reject(&.==(Nil)).first.stringify + "?").id : ivar.type}}", {% end %} ] of String
    {% end %}
  end

  describe "A record" do
    it "exists for every table" do
      tables = [] of Symbol
      {% for name in Records.constants %}
        {% type = Records.constant(name) %}
        {% if type.is_a?(TypeNode) && type.class? %} tables << Records::{{name}}.table {% end %}
      {% end %}
      tables.sort_by(&.to_s).should eq DATABASE.tables.keys.sort_by(&.to_s)
    end

    it "has the columns of its table" do
      {% for name in Records.constants %}
        {% type = Records.constant(name) %}
        {% if type.is_a?(TypeNode) && type.class? %}
          wrong_columns(Records::{{name}}).should be_empty
        {% end %}
      {% end %}
    end

    it "is reached through its company" do
      sources.each do |path, text|
        text.scan(/\bRecords::([A-Z]\w+)\.(\w+[?!]?)/) do |match|
          next if match[2].in?("of", "add", "add_all", "put", "change", "remove", "find", "table")
          file = "src/models/records/#{match[1].underscore}.cr"
          fail "#{path} calls Records::#{match[1]}.#{match[2]}, which does not ask for a company" unless File.read(file).includes?("def self.#{match[2]}")
        end
      end
    end
  end

  describe "SQL" do
    it "is only in src/queries" do
      sources.each do |path, text|
        text = text.gsub(%(DATABASE.with_connection(&.scalar("SELECT 1"))), "") if path == "src/northstar.cr"
        text.matches?(/\bDATABASE\.(query|insert|update|delete|with_connection|exec)\b/).should be_false, "#{path} goes past the records"
      end
    end

    it "names the company in every statement" do
      Dir["src/queries/*.cr"].each do |path|
        File.read(path).scan(/<<-SQL.*?\n(.*?)\n\s*SQL\n/m) do |match|
          next unless match[1].matches?(/\b(FROM|JOIN|UPDATE|INTO)\s/)
          (match[1].includes?("$1") || match[1].includes?("org_id = ")).should be_true, "#{path}: #{match[1]}"
        end
      end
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
      end
      key = {org_id, Records::JournalEntry.of(org_id).query.select(:id).limit(1).first(as: String).as(String)}
      only_grows { Records::JournalEntry.update!(key, description: "Another") }
      only_grows { Records::JournalEntry.delete!(key) }
      only_grows { Records::JournalEntry.delete_by!(org_id: org_id) }
      expect_raises(CQL::Error, "kept by a trigger") { Records::AccountBalance.add(org_id, account: "1010", balance_cents: 1_i64) }
    end
  end

  private def self.only_grows(&) : Nil
    expect_raises(CQL::Error, "only grows") { yield }
  end
end
