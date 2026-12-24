require "./spec_helper"
require "./support/banked"

module Northstar::Specs
  private def self.refusal(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  describe "A bank account through Plaid" do
    around_each { |example| with_services { example.run } }

    it "takes a visit to the bank, and one choice" do
      bank = Banked.new
      PLAID.accounts << PLAID.account("sav", kind: "savings") << PLAID.account("card", type: "credit", kind: "credit card") << PLAID.account("cad", currency: "CAD")
      status, connection = bank.visit
      {status, connection["status"], connection["account"], connection["places"].as_a.map(&.["name"])}
        .should eq({200, "CHOOSING", "First Platypus Bank", ["Plaid chk, ending in 0000", "Plaid sav, ending in 0000"]})
      asked = PLAID.asked_for("/link/token/create").last.json
      {asked["products"], asked["transactions"]["days_requested"], asked["country_codes"]}.should eq({["transactions"], 730, ["US"]})
      asked.to_json.should_not contain(bank.office.email)
      bank.choose(bank.today, "chk")[1]["status"].should eq "CONNECTED"
    end

    it "is for whoever went, once, and only if they finished" do
      bank = Banked.new
      other = Visitor.new.tap(&.sign_in(bank.office.add("Zoe", AccessLevel::OWNER)[1]))
      stranger = Visitor.new.tap(&.sign_in(Office.new.email))
      [other, stranger].each { |visitor| bank.visit(visitor: visitor)[0].should eq 410 }
      refusal(bank.visit(finishing: false)).should eq({422, "Nothing was connected, because signing in at the bank was not finished."})
      state = PLAID.sign_in
      bank.visitor.send("/v1/connections/finish", {state: state})[0].should eq 410
      PLAID.items.should be_empty
      kept = DATABASE.with_connection(&.query_one("SELECT string_agg(visit, ' ') FROM connection_attempts WHERE org_id = $1", bank.office.org_id, as: String))
      PLAID.visits.each_key { |token| kept.should_not contain(token) }
    end

    it "is not offered without an account at Plaid" do
      bank = Banked.new
      ENV.delete("PLAID_SECRET")
      bank.visitor.get("/v1/connections")[1].as_a.find! { |one| one["service"] == "plaid" }["offered"].should be_false
      refusal(bank.visitor.send("/v1/connections/plaid/begin"))[1].should eq "Plaid is not set up here."
    end

    it "sends every line once, whatever changes while it is read" do
      bank = Banked.new
      bank.connect_plaid
      PLAID.page = 2
      PLAID.say("added", "p1", 20.0, bank.today, pending: true)
      PLAID.say("added", "a", -30.0, bank.today - 1.day)
      PLAID.say("added", "b", 7.0, bank.today - 1.day)
      PLAID.say("removed", "b")
      PLAID.say("added", "c", 5.0, bank.today - 90.days)
      PLAID.mutations = 2
      PLAID.update = "INITIAL_UPDATE_COMPLETE"
      bank.sync.should eq [5.minutes]
      bank.lines.map(&.amount).should eq [3000]
      # What was pending settles for another amount, and one that is known gets another.
      PLAID.say("removed", "p1")
      PLAID.say("added", "p2", 21.5, bank.today)
      PLAID.say("modified", "a", -31.0, bank.today)
      PLAID.update = "HISTORICAL_UPDATE_COMPLETE"
      bank.sync.should eq [1.hour]
      {bank.balance, bank.connection.balance, bank.problems}.should eq({3100 - 2150, 1000, [] of String})
      count = bank.lines.size
      bank.sync
      bank.lines.size.should eq count

      PLAID.say("added", "d", 1.0, bank.today)
      PLAID.say("added", "e", 1.0, bank.today)
      PLAID.say("added", "f", 1.0, bank.today)
      PLAID.mutations = 99
      bank.sync.should eq [5.minutes]
      bank.lines.size.should eq count
    end

    it "keeps its place when somebody signs in again" do
      bank = Banked.new
      bank.connect_plaid
      PLAID.say("added", "a", -30.0, bank.today)
      bank.sync
      PLAID.problem = {"ITEM_ERROR", "ITEM_LOGIN_REQUIRED"}
      bank.sync.should eq [nil]
      {bank.connection.status, bank.connection.problem}.should eq({ConnectionStatus::BROKEN, "Your bank asks you to sign in again."})
      bank.work_of("mail").count(&.key.starts_with?("reconnect-plaid")).should eq 1
      # Giving up on the way costs nothing.
      bank.visit(finishing: false)[0].should eq 422
      {PLAID.items.size, bank.connection.status}.should eq({1, ConnectionStatus::BROKEN})

      PLAID.say("added", "b", -1.0, bank.today)
      bank.visit[1]["status"].should eq "CONNECTED"
      asked = PLAID.asked_for("/link/token/create").last.json
      {asked["access_token"]?.nil?, asked["products"]?}.should eq({false, nil})
      bank.sync.should eq [1.hour]
      {bank.lines.size, PLAID.items.size}.should eq({2, 1})
    end

    it "is chosen again when the access is over for good, and nothing counts twice" do
      bank = Banked.new
      bank.connect_plaid
      PLAID.say("added", "a", -30.0, bank.today)
      bank.sync
      PLAID.items.clear
      bank.sync.should eq [nil]
      PLAID.changes.clear
      PLAID.say("added", "other-name", -30.0, bank.today + 1.day, text: "OTHER WORDS")
      bank.visit[1]["status"].should eq "CHOOSING"
      bank.let_go.should eq [nil]
      bank.choose(account: "chk")[0].should eq 200
      bank.sync
      {bank.lines.size, PLAID.items.size}.should eq({1, 1})
    end

    it "still brings the past when it was let go before all of it came" do
      bank = Banked.new
      bank.connect_plaid(bank.today - 20.days)
      PLAID.update = "INITIAL_UPDATE_COMPLETE"
      PLAID.say("added", "new", -5.0, bank.today - 2.days)
      bank.sync
      bank.visitor.send("/v1/connections/plaid", method: "DELETE")
      PLAID.changes.clear
      PLAID.update = "HISTORICAL_UPDATE_COMPLETE"
      PLAID.say("added", "new-again", -5.0, bank.today - 2.days)
      PLAID.say("added", "old", -9.0, bank.today - 19.days)
      bank.visit[1]["from"].should eq Dates::WIRE.format(bank.today - 20.days)
      bank.choose(account: "chk")[0].should eq 200
      bank.sync
      bank.balance.should eq 1400
    end

    it "is read from the opening balances on, also when these come later" do
      month = Dates.of(Azu::Clock.now).at_beginning_of_month
      opening = {start: Dates::WIRE.format(month), bank: 100_000, balances: [{account: "3010", amount: 100_000}], invoices: [] of String, bills: [] of String}
      {month - 9.days, Dates.of(Azu::Clock.now)}.each do |chosen|
        PLAID.begin
        bank = Banked.new
        Books.change(bank.office.org_id, &.start_with(month.shift(months: -1)))
        bank.connect_plaid(chosen)
        bank.sync
        PLAID.say("added", "before", -300.0, month - 5.days)
        PLAID.say("added", "since", -20.0, month)
        status, answer = bank.visitor.command("/v1/opening", {opening: opening})
        {status, answer["error"]?}.should eq({200, nil})
        bank.sync
        {bank.balance, bank.problems}.should eq({102_000, [] of String})
      end
    end

    it "costs nothing once it is disconnected, even if Plaid is silent then" do
      bank = Banked.new
      bank.connect_plaid
      PLAID.failures = 1
      answer = bank.visitor.send("/v1/connections/plaid", method: "DELETE")[1]
      {answer["revoked"], answer["connection"]["status"], bank.connection.sealed_keys, PLAID.items.size}.should eq({false, "DISCONNECTED", nil, 1})
      PLAID.failures = 1
      bank.let_go.should eq [1.hour]
      bank.let_go.should eq [nil]
      PLAID.items.should be_empty
      DATABASE.with_connection(&.query_one("SELECT count(*) FROM accesses_ending WHERE org_id = $1", bank.office.org_id, as: Int64)).should eq 0
      # At once, if it answers.
      bank.visit
      bank.visitor.send("/v1/connections/plaid", method: "DELETE")[1]["revoked"].should be_true
      PLAID.items.should be_empty
    end

    it "keeps its keys, and those of Mercury, out of answers and rows" do
      bank = Banked.new
      said = [bank.visit[1]]
      access, session = PLAID.items.first_key, PLAID.visits.first_key
      PLAID.failures = 1
      said << bank.visitor.send("/v1/connections/plaid", method: "DELETE")[1] << bank.hand_over[1] << bank.visitor.get("/v1/connections")[1] << bank.visitor.get("/v1/books")[1]
      rows = Specs.everything_about(bank.office.org_id)
      rows.should contain("Marsh Coffee LLC")
      [access, session, FakePlaid::SECRET, FakeMercury::TOKEN].each do |secret|
        said.join(&.to_json).should_not contain(secret)
        rows.includes?(secret).should be_false
      end
    end

    it "gives back what it cannot use" do
      bank = Banked.new
      PLAID.accounts = [PLAID.account("card", type: "credit", kind: "credit card")]
      refusal(bank.visit)[1].should eq "There is no checking or savings account in US dollars among those you chose."
      PLAID.items.should be_empty
      PLAID.begin
      bank.connect
      refusal(bank.visitor.send("/v1/connections/plaid/begin"))[1].should eq "Marsh Coffee LLC is connected already. Disconnect it first."
    end
  end
end
