require "./spec_helper"
require "./support/banked"

module Northstar::Specs
  private def self.refusal(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  describe "A bank account at Mercury" do
    around_each { |example| with_services { example.run } }

    it "is chosen with the day its lines begin, before anything is read" do
      bank = Banked.new
      MERCURY.accounts << {id: "acc-2", name: "Mercury Savings", kind: "savings", status: "active"} << {id: "acc-3", name: "Old", kind: "checking", status: "archived"} << {id: "acc-4", name: "Treasury", kind: "treasury", status: "active"}
      status, connection = bank.hand_over(" #{FakeMercury::TOKEN}\n")
      {status, connection["status"], connection["account"], connection["places"].as_a.map(&.["name"]), connection["from"]?}
        .should eq({200, "CHOOSING", "Marsh Coffee LLC", ["Mercury Checking, ending in 2223", "Mercury Savings, ending in 2223"], nil})
      bank.work_of("bank").should be_empty
      refusal(bank.choose)[1].should eq "Choose the day from which lines should come in."
      refusal(bank.choose(bank.today + 1.day))[1].should eq "Choose a day in the last two years."
      refusal(bank.choose(bank.today - 60.days))[1].should start_with("The books are not open on")
      refusal(bank.choose(bank.today, account: "acc-3"))[0].should eq 422
      chosen = bank.choose(bank.today)[1]
      {chosen["status"], chosen["place"], chosen["from"]}.should eq({"CONNECTED", "Mercury Checking, ending in 2223", Dates::WIRE.format(bank.today)})
      bank.work_of("bank").size.should eq 1
    end

    it "needs a token that works, and only an owner may bring one" do
      bank = Banked.new
      refusal(bank.hand_over("secret-token:wrong")).should eq({422, "Mercury does not accept this token. Make a new one there, and connect it again."})
      bank.hand_over("two\nlines")[0].should eq 422
      other = Visitor.new.tap(&.sign_in(bank.office.add("Ann", AccessLevel::BOOKKEEPER)[1]))
      other.send("/v1/connections/mercury", {token: FakeMercury::TOKEN})[0].should eq 403
      MERCURY.failures = 1
      refusal(bank.hand_over)[1].should eq "Mercury did not answer. Try again in a moment."
      JSON.parse(Company.new.send("/v1/connections/mercury", {token: FakeMercury::TOKEN}).body)["error"]["message"].should eq "A sample company has nothing to connect."
    end

    it "sends settled lines once, page by page, and the agent matches what is certain" do
      bank = Banked.new
      bank.visitor.command("/v1/policy", {autoMatch: true}, "PUT")[0].should eq 200
      invoice = bank.invoice
      bank.visitor.command("/v1/invoices/i1/payments", {amount: invoice.total, on: Dates::WIRE.format(bank.today), revision: invoice.revision})[0].should eq 200
      bank.connect
      MERCURY.page = 2
      MERCURY.balance = 42.35
      MERCURY.pay("before", 5.0, bank.today - 9.days)
      MERCURY.pay("a", 30.0, bank.today, "HARBOR INN ACH")
      MERCURY.pay("b", -0.1, bank.today - 1.day, "FEE", party: "Mercury", began: bank.today - 40.days)
      MERCURY.pay("c", 12.45, bank.today - 1.day, nil, party: "Mill Bakery")
      MERCURY.pay("d", 99.0, bank.today, status: "pending")
      bank.sync.should eq [1.hour]
      bank.lines.map { |line| {line.amount, line.description} }.to_set.should eq Set{ {-10_i64, "Mercury, FEE"}, {1245_i64, "Mill Bakery"}, {3000_i64, "HARBOR INN ACH"} }
      bank.connection.balance.should eq 4235
      bank.sync
      bank.lines.size.should eq 3
      bank.work_of("match").each { |item| BankMatching.perform(item) }
      bank.lines.select(&.match).map(&.amount).should eq [3000]
      # It settles for less than it began with.
      MERCURY.pay("d", 98.5, bank.today)
      bank.sync
      {bank.balance, bank.problems}.should eq({3000 + 1245 - 10 + 9850, [] of String})
    ensure
      MERCURY.page = 1_000
    end

    it "takes back what came back" do
      bank = Banked.new
      bank.connect
      MERCURY.pay("a", -30.0, bank.today)
      bank.sync
      MERCURY.pay("a", -30.0, bank.today, status: "reversed")
      2.times { bank.sync }
      {bank.lines.size, bank.balance, bank.problems}.should eq({2, 0, [] of String})
    end

    it "writes nothing twice when two workers ask at once, or one is late" do
      bank = Banked.new
      bank.connect
      MERCURY.pay("a", 30.0, bank.today)
      before = bank.connection
      BankSync.read(bank.office.org_id, before)
      MERCURY.pay("a", 30.0, bank.today, status: "failed")
      BankSync.read(bank.office.org_id, bank.connection)
      # This one asked first, and what it heard is old by now.
      MERCURY.pay("a", 30.0, bank.today)
      BankSync.read(bank.office.org_id, before)
      {bank.lines.size, bank.balance}.should eq({2, 0})

      results = Channel(Nil).new
      MERCURY.pay("b", 7.0, bank.today)
      same = bank.connection
      3.times do
        spawn { BankSync.read(bank.office.org_id, same); results.send(nil) }
      end
      3.times { results.receive }
      bank.lines.count(&.amount.==(700)).should eq 1
    end

    it "changes nothing when somebody disconnects while it is asked" do
      bank = Banked.new
      bank.connect
      MERCURY.pay("a", 30.0, bank.today)
      MERCURY.meanwhile = ->(asked : FakeService::Asked) do
        if asked.path.ends_with?("/transactions")
          MERCURY.meanwhile = nil
          bank.visitor.send("/v1/connections/mercury", method: "DELETE")[0].should eq 200
        end
        nil
      end
      bank.sync
      {bank.lines.size, bank.connection.sealed_keys, bank.sync}.should eq({0, nil, [nil]})
    ensure
      MERCURY.meanwhile = nil
    end

    it "waits when Mercury is silent, and tells the owners when it is over" do
      bank = Banked.new
      bank.connect
      MERCURY.failures = 1
      bank.sync.should eq [5.minutes]
      MERCURY.accounts.clear
      bank.sync.should eq [nil]
      {bank.connection.status, bank.connection.problem}.should eq({ConnectionStatus::BROKEN, "This account at Mercury is closed, or the token may not see it any more."})
      bank.work_of("mail").count(&.key.starts_with?("reconnect-mercury")).should eq 1
      MERCURY.begin
      # Another company's account does not take the place of this one.
      refusal(bank.hand_over)[1].should contain("another account")
    end

    it "is asked at once by an owner, and takes no statements meanwhile" do
      bank = Banked.new
      bank.visitor.send("/v1/connections/mercury/refresh")[0].should eq 422
      bank.connect
      MERCURY.pay("m1", 12.0, bank.today)
      status, connection = bank.visitor.send("/v1/connections/mercury/refresh")
      {status, connection["balance"], bank.lines.map(&.amount)}.should eq({200, bank.connection.balance, [1200]})
      statement = {name: "december.csv", content: "Date,Description,Amount\n#{bank.today.to_s("%F")},Beans,5.00\n"}
      refusal(bank.visitor.command("/v1/bank-lines/import", statement))[1].should start_with("Lines come in from the bank by themselves.")
      MERCURY.failures = 1
      refusal(bank.visitor.send("/v1/connections/mercury/refresh")).should eq({422, "Mercury did not answer. Northstar tries again by itself."})
      bank.visitor.send("/v1/connections/square/refresh")[0].should eq 404
    end

    it "is chosen again when the account is closed, even if only one other is left" do
      bank = Banked.new
      bank.connect
      MERCURY.accounts = [{id: "acc-9", name: "New", kind: "checking", status: "active"}]
      bank.sync.should eq [nil]
      connection = bank.hand_over[1]
      {connection["status"], connection["places"].as_a.map(&.["id"])}.should eq({"CHOOSING", ["acc-9"]})
    end

    it "goes on where it stopped after a new token, and never beside another bank" do
      bank = Banked.new
      bank.connect
      MERCURY.pay("a", 30.0, bank.today)
      bank.sync
      sql "UPDATE connections SET status = 'BROKEN', problem = 'x' WHERE org_id = $1", bank.office.org_id
      bank.hand_over[1]["status"].should eq "CONNECTED"
      MERCURY.pay("b", 1.0, bank.today)
      bank.sync
      bank.lines.size.should eq 2
      refused_by("one_bank_at_a_time") do
        sql "INSERT INTO connections SELECT org_id, 'plaid', account_id, account_name, place_id, places, sealed_keys, status, problem, connected_by, connected_at, began_at, renew_at, worked_at, synced_until, revision, reads_from, cursor, balance_cents FROM connections WHERE org_id = $1", bank.office.org_id
      end
      # Disconnected and connected again, the day follows from the lines there are.
      bank.visitor.send("/v1/connections/mercury", method: "DELETE")[1]["revoked"].should be_false
      bank.hand_over[1]["from"].should eq Dates::WIRE.format(bank.lines.first.on)
    end
  end

  describe "Amounts from a bank" do
    it "are whole cents, or nothing" do
      { {"12.34", 1234}, {"-0.1", -10}, {"5", 500}, {"1234567.89", 123_456_789}, {"-19.99", -1999} }.each do |text, cents|
        Connections::Bank.cents(JSON.parse(text)).should eq cents
      end
      ["12.345", "1e30"].each { |text| expect_raises(Connections::Provider::Silent) { Connections::Bank.cents(JSON.parse(text)) } }
      expect_raises(TypeCastError) { Connections::Bank.cents(JSON.parse(%("5"))) }
    end
  end
end
