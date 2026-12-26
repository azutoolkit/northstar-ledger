require "./spec_helper"

# Money that customers pay ahead: how it gets into the books, what it may pay, and how it goes back.
module Northstar::Specs
  private def self.answer(company : Company, path : String, body, actor : String = "elena") : JSON::Any
    JSON.parse(company.send(path, body, actor: actor).body)
  end

  private def self.said(answer : JSON::Any) : String
    answer.dig?("error", "message").try(&.as_s) || "done"
  end

  private def self.row(company : Company, list : String, id : String) : JSON::Any
    company.books[list].as_a.find!(&.["id"].==(id))
  end

  private def self.match(company : Company, line : String, how, actor : String = "elena") : JSON::Any
    answer(company, "/v1/bank-lines/#{line}/match", {revision: row(company, "bankLines", line)["revision"], how: how}, actor)
  end

  private def self.unmatch(company : Company, line : String) : JSON::Any
    answer(company, "/v1/bank-lines/#{line}/unmatch", {revision: row(company, "bankLines", line)["revision"]})
  end

  # Keeps the 640.00 that nothing explains, and answers with the deposit's id.
  private def self.keep(company : Company, customer : String = "oakline") : String
    said(match(company, "line-40", {kind: "invoices", allocations: [] of String, deposit: {customerId: customer, amount: 64_000}})).should eq("done")
    company.books["deposits"].as_a.find!(&.["voided"].==(false))["id"].as_s
  end

  private def self.use(company : Company, id : String, invoice : String, amount : Int32) : JSON::Any
    answer(company, "/v1/deposits/#{id}/uses", {revision: row(company, "deposits", id)["revision"], invoiceId: invoice, amount: amount})
  end

  private def self.take_off(company : Company, id : String) : JSON::Any
    deposit = row(company, "deposits", id)
    answer(company, "/v1/deposits/#{id}/uses/#{deposit["uses"][0]["id"]}/take-back", {revision: deposit["revision"]})
  end

  # Money that leaves the bank, as a statement would bring it.
  private def self.goes_out(company : Company, amount : Int32, on : String = "2026-12-23", id : String = "line-out") : String
    sql "INSERT INTO bank_lines (org_id, id, on_date, amount_cents, description, revision) VALUES ($1, $2, $3::text::date, $4, 'TRANSFER OUT', 1)", company.org_id, id, on, -amount
    id
  end

  private def self.lines(answer : JSON::Any, entry : String = "entry") : Array({JSON::Any, JSON::Any, JSON::Any})
    (answer[entry]? || answer["entries"].as_a.last)["lines"].as_a.map { |line| {line["account"], line["debit"], line["credit"]} }
  end

  private def self.owed(company : Company, account : String = "2300") : Int64
    company.books["journal"].as_a.flat_map(&.["lines"].as_a).select(&.["account"].==(account)).sum { |line| line["credit"].as_i64 - line["debit"].as_i64 }
  end

  private def self.disagreements(company : Company) : Array(String)
    Books::CheckService.problems(company.org_id)
  end

  OAKLINE_INVOICE = "inv-oakline-2026-12-15"
  JUNIPER_INVOICE = "inv-juniper-2026-12-08"

  describe "A deposit from the bank", tags: "part6" do
    it "is owed to the customer, and leaves with the match that brought it" do
      company = Company.new
      made = match(company, "line-40", {kind: "invoices", allocations: [] of String, deposit: {customerId: "oakline", amount: 64_000}})
      lines(made).should eq([{"1010", 64_000, 0}, {"2300", 0, 64_000}])
      {owed(company), disagreements(company)}.should eq({64_000, [] of String})
      said(unmatch(company, "line-40")).should eq("done")
      {owed(company), disagreements(company)}.should eq({0, [] of String})
      company.books["deposits"].as_a.map(&.["voided"].as_bool).should eq([true])
      keep(company, "juniper").should_not eq(company.books["deposits"][0]["id"])
      disagreements(company).should be_empty
    end

    it "is what an invoice left over, in one entry with the payment" do
      company = Company.new
      how = {kind: "invoices", allocations: [{invoiceId: "inv-parallel-2026-12-03", amount: 238_680}], deposit: {customerId: "parallel", amount: 108_864}}
      made = match(company, "line-41", how)
      made["entries"].as_a.size.should eq(2)
      lines(made).should eq([{"1010", 347_544, 0}, {"1030", 0, 238_680}, {"2300", 0, 108_864}])
      disagreements(company).should be_empty
    end

    it "is refused when it does not add up or belongs to nobody" do
      company = Company.new
      how = ->(customer : String, amount : Int32) { said(match(company, "line-40", {kind: "invoices", allocations: [] of String, deposit: {customerId: customer, amount: amount}})) }
      how.call("nobody", 64_000).should eq("Choose whose deposit this is.")
      how.call("oakline", 63_999).should eq("0.01 is left to match.")
      how.call("oakline", 0).should_not eq("done")
      how.call("oakline", -64_000).should_not eq("done")
      company.books["deposits"].as_a.should be_empty
    end

    it "is never made by the agent that matches by itself" do
      company = Company.new
      BankMatching.perform WorkItem.new(id: 0_i64, org_id: company.org_id, kind: "match", key: "spec", input: JSON.parse(%({"after": 0})), attempts: 0)
      company.books["deposits"].as_a.should be_empty
    end
  end

  describe "A deposit on an invoice", tags: "part6" do
    it "pays part of it, and is taken off again" do
      company = Company.new
      id = keep(company)
      receivable = owed(company, "1020")
      used = use(company, id, OAKLINE_INVOICE, 20_000)
      lines(used).should eq([{"2300", 20_000, 0}, {"1020", 0, 20_000}])
      used["entry"]["source"].should eq(JSON.parse({type: "DEPOSIT", id: OAKLINE_INVOICE}.to_json))
      {used["invoice"]["deposited"], owed(company), owed(company, "1020") - receivable, disagreements(company)}.should eq({20_000, 44_000, 20_000, [] of String})
      said(take_off(company, id)).should eq("done")
      {row(company, "invoices", OAKLINE_INVOICE)["deposited"]?, owed(company), owed(company, "1020"), disagreements(company)}.should eq({nil, 64_000, receivable, [] of String})
    end

    it "pays two invoices, but never more than there is" do
      company = Company.new
      id = keep(company, "parallel")
      said(use(company, id, "inv-parallel-2026-12-03", 40_000)).should eq("done")
      said(use(company, id, "inv-parallel-2026-12-16", 24_001)).should eq("Only 240.00 is left of this deposit.")
      said(use(company, id, "inv-parallel-2026-12-16", 24_000)).should eq("done")
      said(use(company, id, "inv-parallel-2026-12-16", 1)).should eq("Only 0.00 is left of this deposit.")
      {owed(company), disagreements(company)}.should eq({0, [] of String})
    end

    it "is larger than what is owed, and the rest stays" do
      company = Company.new
      id = keep(company)
      said(answer(company, "/v1/invoices/#{OAKLINE_INVOICE}/payments", {revision: row(company, "invoices", OAKLINE_INVOICE)["revision"], amount: 430_000, on: "2026-12-24"})).should eq("done")
      said(use(company, id, OAKLINE_INVOICE, 64_000)).should eq("Only 87.20 is still owed.")
      said(use(company, id, OAKLINE_INVOICE, 8_720)).should eq("done")
      {owed(company), disagreements(company)}.should eq({55_280, [] of String})
      # Nothing is owed any more, so it is no longer among the open ones.
      company.open_books["invoices"].as_a.find(&.["id"].==(OAKLINE_INVOICE)).try(&.["deposited"]).should eq(8_720)
    end

    it "is only for the customer who paid it" do
      company = Company.new
      id = keep(company)
      said(use(company, id, "inv-juniper-2026-12-08", 1)).should eq("This deposit is from another customer.")
      said(use(company, id, OAKLINE_INVOICE, 0)).should eq("The amount must be above zero.")
      said(answer(company, "/v1/deposits/gone/uses", {revision: 1, invoiceId: OAKLINE_INVOICE, amount: 1})).should eq("This deposit does not exist.")
      said(answer(company, "/v1/deposits/#{id}/uses", {revision: 9, invoiceId: OAKLINE_INVOICE, amount: 1})).should contain("changed while you were looking")
    end

    it "keeps the match and the invoice from being undone" do
      company = Company.new
      id = keep(company, "juniper")
      use(company, id, JUNIPER_INVOICE, 20_000)
      said(unmatch(company, "line-40")).should eq("This deposit is used on an invoice. Take that back first.")
      invoice = row(company, "invoices", JUNIPER_INVOICE)
      said(answer(company, "/v1/invoices/#{JUNIPER_INVOICE}/void", {revision: invoice["revision"]})).should eq("A deposit is used on this invoice. Take that back first.")
      entry = row(company, "deposits", id)["uses"][0]["entryId"]
      said(answer(company, "/v1/entries/#{entry}/reverse", {} of String => String)).should eq("Correct this from its invoice.")
    end

    it "is taken back today when the month it was used in is locked" do
      company = Company.new
      id = keep(company)
      use(company, id, OAKLINE_INVOICE, 20_000)
      sql "UPDATE organizations SET fixed_now = '2027-01-05T12:00:00Z' WHERE id = $1", company.org_id
      sql "INSERT INTO accounting_periods (org_id, start_date, end_date, status) VALUES ($1, '2027-01-01', '2027-01-31', 'OPEN')", company.org_id
      sql "UPDATE accounting_periods SET status = 'LOCKED' WHERE org_id = $1 AND start_date = '2026-12-01'", company.org_id
      take_off(company, id)["entry"]["postingDate"].should eq("2027-01-05")
      {owed(company), disagreements(company)}.should eq({64_000, [] of String})
      # Undoing the match that brought it goes into the open month too.
      unmatch(company, "line-40")["entries"][0]["postingDate"].should eq("2027-01-05")
      {owed(company), disagreements(company)}.should eq({0, [] of String})
    end
  end

  describe "A deposit that goes back", tags: "part6" do
    it "is owed no longer, until that match is undone" do
      company = Company.new
      id = keep(company)
      line = goes_out(company, 24_000)
      made = match(company, line, {kind: "paid_back", allocations: [{depositId: id, amount: 24_000}]})
      lines(made).should eq([{"2300", 24_000, 0}, {"1010", 0, 24_000}])
      {owed(company), disagreements(company)}.should eq({40_000, [] of String})
      said(use(company, id, OAKLINE_INVOICE, 40_001)).should eq("Only 400.00 is left of this deposit.")
      said(unmatch(company, "line-40")).should eq("Some of this deposit was paid back. Take that back first.")
      said(unmatch(company, line)).should eq("done")
      {owed(company), row(company, "deposits", id)["refunds"].as_a.size, disagreements(company)}.should eq({64_000, 0, [] of String})
      said(match(company, line, {kind: "paid_back", allocations: [{depositId: id, amount: 24_000}]})).should eq("done")
      disagreements(company).should be_empty
    end

    it "is posted when the books owe it, although the money came and went before" do
      company = Company.new
      sql "UPDATE bank_lines SET on_date = '2026-11-12' WHERE org_id = $1 AND id = 'line-40'", company.org_id
      id = keep(company)
      deposit = row(company, "deposits", id)
      {deposit["cameOn"], deposit["on"], deposit["owedOn"]}.should eq({"2026-11-12", "2026-12-24", "2026-12-24"})
      made = match(company, goes_out(company, 64_000, "2026-12-02"), {kind: "paid_back", allocations: [{depositId: id, amount: 64_000}]})
      {made["entries"].as_a.last["postingDate"], owed(company), disagreements(company)}.should eq({"2026-12-24", 0, [] of String})
    end

    it "is posted after a use of it was taken back, so nothing is ever owed below zero" do
      company = Company.new
      id = keep(company)
      use(company, id, OAKLINE_INVOICE, 64_000)
      take_off(company, id)
      made = match(company, goes_out(company, 64_000, "2026-12-22"), {kind: "paid_back", allocations: [{depositId: id, amount: 64_000}]})
      made["entries"].as_a.last["postingDate"].should eq("2026-12-24")
      refused_by("is posted: reverse it") { sql "UPDATE deposits SET owed_on = '2026-12-21' WHERE org_id = $1", company.org_id }
    end

    it "is refused for money that was used, that came later, or that came in" do
      company = Company.new
      id = keep(company)
      back = ->(line : String, amount : Int32) { said(match(company, line, {kind: "paid_back", allocations: [{depositId: id, amount: amount}]})) }
      back.call(goes_out(company, 1_000, "2026-12-20", "line-early"), 1_000).should eq("This deposit came after this money left.")
      back.call("line-43", 1_000).should eq("Money coming in does not pay a deposit back.")
      use(company, id, OAKLINE_INVOICE, 20_000)
      back.call(goes_out(company, 64_000), 64_000).should eq("Only 440.00 is left of this deposit. Take back what was used of it first.")
      twice = {kind: "paid_back", allocations: [{depositId: id, amount: 32_000}, {depositId: id, amount: 32_000}]}
      said(match(company, "line-out", twice)).should eq("The same deposit is chosen twice.")
    end

    it "takes an owner above the limit, also in small parts" do
      company = Company.new
      id = keep(company)
      sql "UPDATE organizations SET dual_approval_above_cents = 30000 WHERE id = $1", company.org_id
      {"line-1st", "line-2nd"}.each { |line| goes_out(company, 20_000, id: line) }
      back = ->(line : String, actor : String) { said(match(company, line, {kind: "paid_back", allocations: [{depositId: id, amount: 20_000}]}, actor)) }
      back.call("line-1st", "tom").should eq("done")
      back.call("line-2nd", "tom").should contain("only an owner may do this")
      back.call("line-2nd", "elena").should eq("done")
      disagreements(company).should be_empty
    end
  end

  describe "A deposit at a payment service", tags: "part6" do
    it "is what a payment without an invoice was, and what a refund gives back" do
      company = Company.new(Snapshot.from_json(SERVICE_BOOKS))
      before = owed(company)
      disagreements(company).should be_empty
      back = row(company, "movements", "mv-ahead-back")
      made = answer(company, "/v1/movements/mv-ahead-back/post", {revision: back["revision"], how: {kind: "deposit"}})
      lines(made).should eq([{"2300", 4_000, 0}, {"1030", 0, 4_000}])
      {owed(company), disagreements(company)}.should eq({before - 4_000, [] of String})
      said(answer(company, "/v1/movements/mv-ahead/reopen", {revision: row(company, "movements", "mv-ahead")["revision"]})).should eq("Some of this deposit was paid back. Take that back first.")
      said(answer(company, "/v1/movements/mv-ahead-back/reopen", {revision: made["movement"]["revision"]})).should eq("done")
      row(company, "movements", "mv-ahead-back")["depositId"].should eq(back["depositId"])
      said(answer(company, "/v1/movements/mv-ahead/reopen", {revision: row(company, "movements", "mv-ahead")["revision"]})).should eq("done")
      {row(company, "movements", "mv-ahead")["depositId"]?, disagreements(company)}.should eq({nil, [] of String})
      again = {revision: row(company, "movements", "mv-ahead-back")["revision"], how: {kind: "deposit"}}
      said(answer(company, "/v1/movements/mv-ahead-back/post", again)).should eq("One of these deposits does not exist.")
    end
  end

  describe "Reading deposits", tags: "part6" do
    it "lists those of one customer, and one with all that belongs to it" do
      company = Company.new
      id = keep(company)
      use(company, id, OAKLINE_INVOICE, 64_000)

      company.get("/v1/deposits?customer=juniper").body.should_not contain(id)
      company.get("/v1/deposits?customer=oakline").body.should contain(id)
      one = JSON.parse(company.get("/v1/deposits/#{id}").body)
      one["deposits"].as_a.map(&.["id"]).should eq([id])
      one["invoices"].as_a.map(&.["id"]).should contain(OAKLINE_INVOICE)
      one["journal"].as_a.map(&.["id"]).should contain(one["deposits"][0]["uses"][0]["entryId"])
      Company.new.get("/v1/deposits/#{id}").body.should_not contain("oakline")
    end
  end

  describe "PostgreSQL and a deposit", tags: "part6" do
    it "keeps it as it was posted, and never lets it pay too much" do
      company = Company.new
      id = keep(company)
      use(company, id, OAKLINE_INVOICE, 20_000)
      org = company.org_id
      refused_by("is posted: reverse it") { sql("UPDATE deposits SET amount_cents = 1 WHERE org_id = $1", org) }
      refused_by("is posted: reverse it") { sql("UPDATE deposits SET customer_id = 'juniper' WHERE org_id = $1", org) }
      refused_by("deposit_not_overused") { sql("UPDATE deposits SET settled_cents = 64001 WHERE org_id = $1", org) }
      refused_by("used_deposit_not_voided") { sql("UPDATE deposits SET voided = TRUE WHERE org_id = $1", org) }
      refused_by("invoice_not_overpaid") { sql("UPDATE invoices SET deposited_cents = total_cents + 1 WHERE org_id = $1 AND id = $2", org, OAKLINE_INVOICE) }
      refused_by("void_invoice_has_no_deposit") { sql("UPDATE invoices SET state = 'VOID' WHERE org_id = $1 AND id = $2", org, OAKLINE_INVOICE) }
      refused_by("deposit_of_line") do
        sql <<-SQL, org
          INSERT INTO deposits (org_id, id, customer_id, on_date, came_on, owed_on, amount_cents, settled_cents, line_id, entry_id, voided, revision)
          SELECT org_id, 'again', customer_id, on_date, came_on, owed_on, amount_cents, 0, line_id, entry_id, FALSE, 1 FROM deposits WHERE org_id = $1
          SQL
      end
    end

    it "sees when the books and the deposits disagree" do
      company = Company.new
      id = keep(company)
      use(company, id, OAKLINE_INVOICE, 20_000)
      sql "UPDATE deposit_uses SET amount_cents = 19999 WHERE org_id = $1", company.org_id
      disagreements(company).should eq(["Invoice #{OAKLINE_INVOICE} does not agree with the deposits used on it", "Deposit #{id} does not agree with its uses and refunds"])
      sql "UPDATE deposits SET settled_cents = 19999 WHERE org_id = $1", company.org_id
      disagreements(company).join.should contain("Customer Deposits is -440.00, and its documents come to -440.01")
    end
  end
end
