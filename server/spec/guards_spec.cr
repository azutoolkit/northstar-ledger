require "./spec_helper"

# Every promise here is broken on purpose with plain SQL. PostgreSQL must refuse without any help from the server.
module Northstar::Specs
  private def self.entry(org_id : Int64, id : String, date : String = "2026-12-20", key : String = id, reverses : String? = nil, total : Int64 = 100_i64)
    DATABASE.with_connection &.exec(<<-SQL, org_id, id, date, key, reverses, total)
      INSERT INTO journal_entries (org_id, id, number, posting_date, source_type, source_id, description, actor_id,
        idempotency_key, reverses_id, posted_at, line_count, total_cents)
      SELECT $1, $2, MAX(number) + 1, $3::text::date, 'BANK', 'spec', 'Spec', 'elena', $4, $5, now(), 2, $6 FROM journal_entries WHERE org_id = $1
      SQL
  end

  private def self.line(org_id : Int64, entry_id : String, number : Int32, account : String, debit : Int64, credit : Int64)
    DATABASE.with_connection &.exec("INSERT INTO journal_lines VALUES ($1, $2, $3, $4, $5, $6)", org_id, entry_id, number, account, debit, credit)
  end

  private def self.pair(org_id : Int64, entry_id : String, debit : Int64 = 100_i64, credit : Int64 = 100_i64, first : Int32 = 1)
    line(org_id, entry_id, first, "5100", debit, 0_i64)
    line(org_id, entry_id, first + 1, "1010", 0_i64, credit)
  end

  describe "PostgreSQL" do
    it "takes an entry that balances, so the refusals below mean something" do
      org = Company.new.org_id
      DATABASE.transaction { entry(org, "ok"); pair(org, "ok") }
      DATABASE.query.from(:journal_lines).where(org_id: org, entry_id: "ok").count.get(Int64).should eq 2
    end

    it "refuses an entry whose sides differ" do
      org = Company.new.org_id
      refused_by("does not balance") { DATABASE.transaction { entry(org, "x"); pair(org, "x", 100_i64, 99_i64) } }
    end

    it "refuses an entry without lines" do
      org = Company.new.org_id
      refused_by("does not balance") { entry(org, "x") }
    end

    it "refuses a balanced pair of lines added to an entry that is already posted" do
      org = Company.new.org_id
      refused_by("does not balance") { DATABASE.transaction { pair(org, "je-1", first: 90) } }
    end

    it "refuses a line that is both sides, neither, or negative" do
      org = Company.new.org_id
      [{5_i64, 5_i64}, {0_i64, 0_i64}, {-5_i64, 0_i64}].each do |debit, credit|
        refused_by("line_is_one_sided") { line(org, "je-1", 90, "5100", debit, credit) }
      end
    end

    it "refuses an entry in a locked period, or in none" do
      org = Company.new.org_id
      {"2026-11-15", "2027-03-01"}.each do |date|
        refused_by("not in an open period") { DATABASE.transaction { entry(org, "x", date); pair(org, "x") } }
      end
    end

    it "makes locking a period wait for an entry on its way into it" do
      org = Company.new.org_id
      locked = Channel(Exception?).new
      DATABASE.transaction do
        entry(org, "x")
        pair(org, "x")
        spawn do
          DATABASE.with_connection do |connection|
            connection.exec "SET lock_timeout = '200ms'"
            connection.exec "UPDATE accounting_periods SET status = 'LOCKED' WHERE org_id = $1 AND status = 'OPEN'", org
          ensure
            connection.exec "RESET lock_timeout"
          end
          locked.send(nil)
        rescue error
          locked.send(error)
        end
        locked.receive.to_s.should contain("lock timeout")
      end
    end

    it "never opens, changes or removes a locked month" do
      org = Company.new.org_id
      [
        "UPDATE accounting_periods SET status = 'OPEN' WHERE org_id = $1 AND status = 'LOCKED'",
        "UPDATE accounting_periods SET end_date = end_date - 1 WHERE org_id = $1 AND status = 'LOCKED'",
        "DELETE FROM accounting_periods WHERE org_id = $1 AND status = 'LOCKED'",
      ].each { |statement| refused_by("A locked month is permanent") { sql statement, org } }
      refused_by("A locked month is permanent") { sql "TRUNCATE accounting_periods" }
    end

    it "never changes or deletes what was posted" do
      org = Company.new.org_id
      %w[journal_entries journal_lines commands].each do |table|
        refused_by("is permanent") { Specs.sql("UPDATE #{table} SET org_id = org_id WHERE org_id = $1", org) }
        refused_by("is permanent") { Specs.sql("DELETE FROM #{table} WHERE org_id = $1", org) }
      end
    end

    # Locks every table, so it cannot run beside another process that uses them.
    it "never empties a table of what was posted", tags: "alone" do
      %w[journal_entries journal_lines commands].each do |table|
        refused_by("is permanent") { Specs.sql("TRUNCATE #{table} CASCADE") }
      end
    end

    it "reverses an entry once, and posts a key once" do
      org = Company.new.org_id
      DATABASE.transaction { entry(org, "first", reverses: "je-1"); pair(org, "first") }
      refused_by("entry_reversed_once") { DATABASE.transaction { entry(org, "second", reverses: "je-1"); pair(org, "second") } }
      refused_by("entry_key_once") { DATABASE.transaction { entry(org, "third", key: "first"); pair(org, "third") } }
    end

    it "keeps organizations apart" do
      mine, theirs = Company.new, Company.new
      mine.send("/v1/entries/je-0/reverse", {} of String => String).status_code.should eq 404
      DATABASE.transaction { entry(theirs.org_id, "theirs"); pair(theirs.org_id, "theirs") }
      refused_by("is not in these books") { line(mine.org_id, "theirs", 3, "5100", 1_i64, 0_i64) }
    end

    it "does not let periods overlap" do
      org = Company.new.org_id
      refused_by("periods_do_not_overlap") do
        Specs.sql("INSERT INTO accounting_periods VALUES ($1, '2026-12-15', '2027-01-15', 'OPEN')", org)
      end
    end

    it "keeps one bill per vendor and number, whatever its letters look like" do
      org = Company.new.org_id
      refused_by("bill_number_once") do
        Specs.sql("INSERT INTO bills SELECT org_id, 'copy', vendor_id, upper(number), bill_date, due_date, amount_cents, 0, account, false, entry_id, NULL FROM bills WHERE org_id = $1 AND NOT voided LIMIT 1", org)
      end
    end

    it "does not let an invoice be paid past its total, or changed once it is final" do
      org = Company.new.org_id
      refused_by("invoice_not_overpaid") { Specs.sql("UPDATE invoices SET paid_cents = total_cents + 1, credited_cents = 0 WHERE org_id = $1 AND state = 'ISSUED'", org) }
      refused_by("is finalized") { Specs.sql("UPDATE invoices SET total_cents = total_cents + 1 WHERE org_id = $1 AND state = 'ISSUED'", org) }
      refused_by("is finalized") { Specs.sql("UPDATE invoices SET state = 'DRAFT' WHERE org_id = $1 AND state = 'ISSUED'", org) }
    end

    it "counts one approval per person" do
      org = Company.new.org_id
      approve = "INSERT INTO proposal_approvals SELECT org_id, id, 'elena', now() FROM proposals WHERE org_id = $1 AND status = 'PENDING' LIMIT 1"
      Specs.sql("DELETE FROM proposal_approvals WHERE org_id = $1", org)
      Specs.sql(approve, org)
      refused_by("proposal_approvals_pkey") { Specs.sql(approve, org) }
    end
  end

  describe "A payment to a vendor" do
    it "is taken back once, and never while the bank has it" do
      company = Company.new
      bill = company.books["bills"].as_a.find! { |each| each["paid"] == 0 && !each["voided"].as_bool }
      paid = JSON.parse(company.send("/v1/bills/#{bill["id"]}/payments", {revision: bill["revision"], amount: 100, on: "2026-12-24"}).body)
      {paid["bill"]["paid"], paid["bill"]["revision"]}.should eq({100, 2})
      payment = paid["payment"]["id"].as_s
      Books::CheckService.problems(company.org_id).should be_empty
      line = company.books["bankLines"].as_a.first["id"].as_s
      back = JSON.parse(company.send("/v1/bills/#{bill["id"]}/payments/#{payment}/reverse", {revision: 2}).body)
      back["entry"]["reversesId"].should eq paid["entry"]["id"]
      refused_by("reversed_bill_payment_not_at_bank") { Specs.sql("UPDATE bill_payments SET bank_line_id = $3 WHERE org_id = $1 AND id = $2", company.org_id, payment, line) }
      again = company.send("/v1/bills/#{bill["id"]}/payments/#{payment}/reverse", {revision: 3})
      JSON.parse(again.body)["error"]["code"].should eq "not_found"
      company.books["bills"].as_a.find!(&.["id"].== bill["id"])["paid"].should eq 0
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "changes nothing else on the bill" do
      org = Company.new.org_id
      refused_by("is posted: reverse it instead") { Specs.sql("UPDATE bills SET amount_cents = amount_cents + 1 WHERE org_id = $1", org) }
    end
  end

  describe Books::CheckService do
    it "notices when a bill no longer agrees with its payments" do
      org = Company.new.org_id
      Specs.sql("UPDATE bill_payments SET reversal_id = entry_id WHERE org_id = $1 AND bank_line_id IS NULL", org)
      Books::CheckService.problems(org).any?(&.starts_with?("Bill ")).should be_true
    end

    it "notices when a document no longer agrees with the journal" do
      org = Company.new.org_id
      Books::CheckService.problems(org).should be_empty
      Specs.sql("UPDATE bills SET paid_cents = amount_cents WHERE org_id = $1 AND paid_cents = 0 AND NOT voided", org)
      Books::CheckService.problems(org).first.should start_with("Accounts Payable is ")
    end
  end
end
