require "./spec_helper"
require "./support/fake_claude"

# What a careless or hostile hand on the machine, the database or Redis can do.
module Northstar::Specs
  ROLE       = "northstar_spec_server"
  OWNER_URL  = ENV["DATABASE_URL"]
  SERVER_URL = URI.parse(OWNER_URL).tap(&.user=(ROLE)).to_s

  # How the program ends that is started with these settings, and what it says.
  private def self.ending(command : String, **settings) : String
    given = {} of String => String
    settings.each { |name, value| given[name.to_s.upcase] = value }
    ending(command, given)
  end

  private def self.ending(command : String, settings : Hash(String, String)) : String
    environment = {
      "DATABASE_URL" => OWNER_URL, "REDIS_URL" => WorkerProcess::REDIS, "CRYSTAL_ENV" => "production", "MAIL_URL" => "smtp://user:pass@127.0.0.1:1",
      "NORTHSTAR_SAMPLE" => "false", "HOST" => "127.0.0.1", "PORT" => "0", "LOG_LEVEL" => "error", "NORTHSTAR_URL" => "https://books.example.com",
    }
    environment.merge!(settings)
    said = IO::Memory.new
    process = Process.new(WorkerProcess::BINARY, [command], env: environment, output: said, error: said)
    ended = Channel(Process::Status).new(1)
    spawn { ended.send(process.wait) }
    select
    when status = ended.receive
      "#{status.success? ? "ended" : "refused"}: #{said}"
    when timeout(3.seconds)
      process.terminate
      ended.receive
      "running"
    end
  end

  # Runs the block the way the server of a real company does.
  private def self.as_server(& : -> T) : T forall T
    DATABASE.transaction do
      sql %(SET LOCAL ROLE "#{ROLE}")
      yield
    end.as(T)
  end

  describe "Starting" do
    before_all do
      sql %(DO $$ BEGIN CREATE ROLE "#{ROLE}" LOGIN; EXCEPTION WHEN duplicate_object THEN NULL; END $$)
      Grants.give(ROLE)
    end

    after_all do
      sql %(DROP OWNED BY "#{ROLE}")
      sql %(DROP ROLE "#{ROLE}")
    end

    it "in production needs a role that could not switch the guards off" do
      ending("serve").should match(/refused: .*owns the tables/)
      ending("work").should match(/refused: .*owns the tables/)
      ending("serve", DATABASE_URL: SERVER_URL).should eq("running")
    end

    it "in production needs a way to send mail" do
      safe = "redis://:spec@127.0.0.1:6399/1"
      ending("work", DATABASE_URL: SERVER_URL, REDIS_URL: safe, MAIL_URL: "log:").should match(/refused: .*Set MAIL_URL/)
      ending("work", DATABASE_URL: SERVER_URL, REDIS_URL: safe, MAIL_FROM: "").should match(/refused: .*Set MAIL_FROM/)
    end

    it "in production needs the address that links in mails lead to" do
      safe = "redis://:spec@127.0.0.1:6399/1"
      ["", "http://books.example.com"].each do |address|
        ending("work", DATABASE_URL: SERVER_URL, REDIS_URL: safe, MAIL_FROM: "books@example.com", NORTHSTAR_URL: address).should match(/refused: .*Set NORTHSTAR_URL/)
      end
    end

    it "in production takes no play money, and sends nobody to a stand-in" do
      {"PAYMENTS_SANDBOX" => "true", "SQUARE_APP_ID" => "sandbox-sq0idb-x"}.each do |name, value|
        ending("serve", {name => value, "DATABASE_URL" => SERVER_URL}).should match(/refused: .*play money/)
      end
      %w[PAYPAL_URL QUICKBOOKS_URL XERO_URL NETSUITE_URL].each do |name|
        ending("serve", {name => "http://127.0.0.1:1", "DATABASE_URL" => SERVER_URL}).should match(/refused: .*Remove #{name}/)
      end
    end

    it "needs the number of a company that pays through Plaid, and an account there" do
      given = {"DATABASE_URL" => SERVER_URL, "PLAID_CLIENT_ID" => "id", "PLAID_SECRET" => "secret"}
      ending("serve", given.merge({"PLAID_TRANSFER_COMPANY" => "Marsh & Daughters"})).should match(/refused: .*number of a company/)
      ending("serve", given.merge({"PLAID_TRANSFER_COMPANY" => "1", "PLAID_SECRET" => ""})).should match(/refused: .*needs PLAID_CLIENT_ID/)
      ending("serve", given.merge({"PLAID_TRANSFER_COMPANY" => "1"})).should eq("running")
    end

    it "in production needs a password for Redis, and no sample" do
      ending("work", DATABASE_URL: SERVER_URL).should match(/refused: .*REDIS_URL needs a password/)
      ending("serve", DATABASE_URL: SERVER_URL, NORTHSTAR_SAMPLE: "true").should contain("cannot be on in production")
    end

    it "without saying that it is production keeps to this machine" do
      ending("serve", CRYSTAL_ENV: "development", HOST: "0.0.0.0").should match(/refused: .*Only this machine/)
      ending("serve", CRYSTAL_ENV: "development").should match(/refused: .*CRYSTAL_ENV is not production/)
      ending("work", CRYSTAL_ENV: "development").should match(/refused: .*CRYSTAL_ENV is not production/)
    end

    describe "as that role" do
      it "does all the work" do
        company = Company.new
        proposal = company.books["proposals"].as_a.find! { |each| each["id"] == "p-meridian" }
        as_server do
          company.send("/v1/proposals/p-meridian/approve", {revision: proposal["revision"]}).status_code.should eq(200)
          company.send("/v1/customers", {id: "c-1", name: "Harbor Inn", termsDays: 14}).status_code.should eq(200)
          Books.change(company.org_id, &.open_months_ahead)
          Books::CheckService.problems(company.org_id).should be_empty
        end
      end

      it "cannot touch what guards the ledger, or what was posted" do
        [
          "ALTER TABLE journal_lines DISABLE TRIGGER posted_is_permanent",
          "SET LOCAL session_replication_role = replica",
          "DROP TRIGGER locked_is_permanent ON accounting_periods",
          "UPDATE journal_entries SET description = 'x'",
          "DELETE FROM commands",
          "TRUNCATE accounting_periods CASCADE",
          "UPDATE account_balances SET balance_cents = 0",
          "DELETE FROM invoices",
          "DELETE FROM cql_schema_migrations",
          "CREATE TABLE mine (id int)",
          # A table of this name would answer the guards in place of the real one.
          "CREATE TEMPORARY TABLE accounting_periods (org_id bigint)",
        ].each { |statement| refused_by("42501") { as_server { sql statement } } }
      end
    end
  end

  it "The guards ask the real tables, whatever temporary ones there are" do
    company = Company.new
    entry = "INSERT INTO public.journal_entries (org_id, id, number, posting_date, source_type, source_id, description, actor_id, idempotency_key, posted_at, line_count, total_cents) " \
            "VALUES (#{company.org_id}, 'je-x', 9999, '2026-11-02', 'BILL', 'x', 'x', 'tom', 'x', now(), 2, 1)"
    refused_by("23514") do
      DATABASE.transaction do
        sql "CREATE TEMPORARY TABLE accounting_periods ON COMMIT DROP AS SELECT #{company.org_id}::bigint org_id, '2000-01-01'::date start_date, '2100-01-01'::date end_date, 'OPEN'::text status"
        sql entry
      end
    end
    refused_by("23514") do
      DATABASE.transaction do
        sql "CREATE TEMPORARY TABLE journal_entries (LIKE public.journal_entries) ON COMMIT DROP"
        sql "CREATE TEMPORARY TABLE journal_lines (LIKE public.journal_lines) ON COMMIT DROP"
        sql entry.sub("2026-11-02", "2026-12-02")
        sql "SET CONSTRAINTS ALL IMMEDIATE"
      end
    end
  end

  describe "Work that comes back from Redis" do
    arrived = ->(company : Company, status : String) do
      books = Books.change(company.org_id) do |found|
        file = IncomingDocuments::Content.of("%PDF-#{Random::Secure.hex}".to_slice) || raise "no file"
        IncomingDocuments.new(found).add("bill.pdf", file, nil, "tom")
      end
      sql "UPDATE documents SET status = $3 WHERE org_id = $1 AND id = $2", company.org_id, books.id, status
      id = DATABASE.with_connection(&.query_one("SELECT max(id) FROM job_outbox WHERE org_id = $1", company.org_id, as: Int64))
      {books.id, id}
    end

    it "is refused when its row is about something else" do
      ours, theirs = Company.new, Company.new
      document, _ = arrived.call(ours, "RECEIVED")
      other, work = arrived.call(theirs, "RECEIVED")
      BillIntake::Input.new(theirs.org_id, other, work).check
      [{ours.org_id, document}, {theirs.org_id, document}, {ours.org_id, other}].each do |org_id, id|
        expect_raises(Exception, "is not about") { BillIntake::Input.new(org_id, id, work).check }
      end
    end

    it "does not post a bill that has been left to people" do
      company = Company.new
      document, work = arrived.call(company, "RECEIVED")
      facts = BillFacts.new(
        vendor: "Brightline Freight", number: "BF-91900", bill_date: Time.utc(2026, 12, 23), due_date: nil, amount: 65_000_i64,
        lines: [DocumentLine.new(description: "Deliveries", amount: 65_000_i64)], bank_last4: "4402", purchase_order: nil, account: nil, summary: "Deliveries",
      )
      Books.change(company.org_id) { |books| IncomingDocuments.new(books).keep_facts(document, facts) }
      input = BillIntake::Input.new(company.org_id, document, work)
      sql "UPDATE organizations SET auto_post = false WHERE id = $1", company.org_id
      BillIntake::Propose.new.propose(input)
      BillIntake::Post.new.post(input).should be_true
      sql "UPDATE organizations SET auto_post = true WHERE id = $1", company.org_id
      # The same step once more: it still waits.
      BillIntake::Post.new.post(input).should be_true
      BillIntake::Propose.new.propose(input)
      company.books["proposals"].as_a.count { |one| one["document"]["fileId"]?.try(&.as_s) == document }.should eq(1)
      company.books["bills"].as_a.count { |bill| bill["number"] == "BF-91900" }.should eq(0)
    end
  end
end
