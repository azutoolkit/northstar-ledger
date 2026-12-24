require "./spec_helper"
require "./support/office"
require "./support/services"

module Northstar::Specs
  private def self.signed_in(email : String) : Visitor
    Visitor.new.tap(&.sign_in(email))
  end

  # Goes to Square, and is on the way back.
  private def self.begun(owner : Visitor) : String
    status, answer = owner.send("/v1/connections/square/begin")
    status.should eq 200
    URI.parse(answer["address"].as_s).query_params["state"]
  end

  private def self.shown(visitor : Visitor, service : String) : JSON::Any
    visitor.get("/v1/connections")[1].as_a.find! { |one| one["service"] == service }
  end

  # Every row of a company in every table, and all of the few tables that belong to none.
  private def self.everything_about(org_id : Int64) : String
    tables = DATABASE.with_connection(&.query_all(<<-SQL, as: {String, Bool}))
      SELECT tablename::text, EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = tablename AND column_name = 'org_id')
      FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'organizations'
      SQL
    tables.join do |table, has_company|
      mine = "WHERE org_id = #{org_id}" if has_company
      DATABASE.with_connection(&.query_one(%(SELECT COALESCE(string_agg(t::text, ' '), '') FROM "#{table}" t #{mine}), as: String))
    end
  end

  private def self.refusal(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  describe "Connecting Square" do
    around_each { |example| with_services { example.run } }

    it "takes one click, and asks only for what is needed" do
      office = Office.new
      owner = signed_in(office.email)
      shown(owner, "square").as_h.select("status", "offered").should eq({"status" => "DISCONNECTED", "offered" => true})
      address = URI.parse(owner.send("/v1/connections/square/begin")[1]["address"].as_s)
      {address.path, address.query_params["client_id"], address.query_params["session"]}.should eq({"/oauth2/authorize", FakeSquare::APP, "false"})
      address.query_params["scope"].split(' ').none?(&.matches?(/REFUND|BANK|CUSTOMERS|EMPLOYEE/)).should be_true

      status, connection = owner.send("/v1/connections/finish", {state: address.query_params["state"], code: SQUARE.allow})
      {status, connection["status"], connection["account"], connection["place"], connection["by"]}.should eq({200, "CONNECTED", "Marsh Coffee", "Shop L-1", "Ada Marsh"})
      viewer = signed_in(office.add("Tom", AccessLevel::VIEWER)[1])
      shown(viewer, "square")["account"].should eq "Marsh Coffee"
    end

    it "takes an answer once, in time, and only from whoever went" do
      office = Office.new
      owner = signed_in(office.email)
      other = signed_in(office.add("Zoe", AccessLevel::OWNER)[1])
      stranger = signed_in(Office.new.email)
      state = begun(owner)
      [other, stranger].each { |visitor| visitor.send("/v1/connections/finish", {state: state, code: SQUARE.allow}).first.should eq 410 }
      owner.send("/v1/connections/finish", {state: state, code: SQUARE.allow}).first.should eq 200
      owner.send("/v1/connections/finish", {state: state, code: SQUARE.allow}).first.should eq 410
      late = begun(owner)
      sql "UPDATE connection_attempts SET expires_at = now() - interval '1 second' WHERE org_id = $1", office.org_id
      owner.send("/v1/connections/finish", {state: late, code: SQUARE.allow}).first.should eq 410
      # A code Square never gave.
      refusal(owner.send("/v1/connections/finish", {state: begun(owner), code: "made-up"})).should eq({422, "Square did not accept the answer. Connect it again."})
    end

    it "asks which location when there are several that take dollars" do
      SQUARE.places = [{"L-1", "USD", "CREDIT_CARD_PROCESSING"}, {"L-2", "USD", "CREDIT_CARD_PROCESSING"}, {"L-3", "CAD", "CREDIT_CARD_PROCESSING"}, {"L-4", "USD", "OTHER"}]
      owner = signed_in(Office.new.email)
      connection = owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow})[1]
      {connection["status"], connection["places"].as_a.map(&.["id"])}.should eq({"CHOOSING", ["L-1", "L-2"]})
      owner.send("/v1/connections/square/place", {placeId: "L-3", revision: connection["revision"]}).first.should eq 422
      owner.send("/v1/connections/square/place", {placeId: "L-2", revision: 9}).first.should eq 409
      chosen = owner.send("/v1/connections/square/place", {placeId: "L-2", revision: connection["revision"]})[1]
      {chosen["status"], chosen["place"], chosen["places"]?}.should eq({"CONNECTED", "Shop L-2", nil})
      # The same account again keeps its location.
      owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow})[1]["place"].should eq "Shop L-2"
      # Unless it was disconnected, which is how to change it.
      owner.send("/v1/connections/square", method: "DELETE").first.should eq 200
      again = owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow})[1]
      {again["status"], again["place"]?}.should eq({"CHOOSING", nil})
      owner.send("/v1/connections/square/place", {placeId: "L-1", revision: again["revision"]})[1]["place"].should eq "Shop L-1"

      SQUARE.places = [{"L-3", "CAD", "CREDIT_CARD_PROCESSING"}]
      other = signed_in(Office.new.email)
      refusal(other.send("/v1/connections/finish", {state: begun(other), code: SQUARE.allow}))[1].should contain("no location that takes card payments in US dollars")
    ensure
      SQUARE.places = [{"L-1", "USD", "CREDIT_CARD_PROCESSING"}]
    end

    it "gives back at once what it is not going to use" do
      owner = signed_in(Office.new.email)
      owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow}).first.should eq 200
      kept, SQUARE.merchant = SQUARE.tokens.size, "M-another"
      refusal(owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow}))[1].should contain("another account")
      SQUARE.tokens.size.should eq kept
    end

    it "deletes the keys when it ends, and gives them back at Square" do
      office = Office.new
      owner = signed_in(office.email)
      owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow}).first.should eq 200
      token = SQUARE.tokens.last
      status, answer = owner.send("/v1/connections/square", method: "DELETE")
      {status, answer["revoked"], answer["connection"]["status"]}.should eq({200, true, "DISCONNECTED"})
      SQUARE.tokens.should_not contain(token)
      DATABASE.with_connection(&.query_one("SELECT sealed_keys IS NULL FROM connections WHERE org_id = $1", office.org_id, as: Bool)).should be_true
      owner.send("/v1/connections/square", method: "DELETE").first.should eq 404

      owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow}).first.should eq 200
      SQUARE.failures = 1
      owner.send("/v1/connections/square", method: "DELETE")[1]["revoked"].should be_false
      shown(owner, "square")["status"].should eq "DISCONNECTED"
    end

    it "says so when Square is silent, and changes nothing" do
      owner = signed_in(Office.new.email)
      SQUARE.failures = 1
      refusal(owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow})).should eq({422, "Square did not answer. Try again in a moment."})
      shown(owner, "square")["status"].should eq "DISCONNECTED"
    end
  end

  describe "Connecting PayPal" do
    around_each { |example| with_services { example.run } }

    it "checks the keys at once" do
      owner = signed_in(Office.new.email)
      refusal(owner.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: "wrong"})).should eq({422, "PayPal does not know this client ID and secret."})
      complete, PAYPAL.scope = PAYPAL.scope, "https://uri.paypal.com/services/payments/realtimepayment"
      refusal(owner.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: FakePayPal::SECRET}))[1].should contain("Transaction search")
      PAYPAL.scope = complete
      status, connection = owner.send("/v1/connections/paypal", {clientId: " #{FakePayPal::ID} ", secret: FakePayPal::SECRET})
      {status, connection["status"], connection["account"]}.should eq({200, "CONNECTED", "Account #{PAYPAL.account}"})
    end

    it "wants the first account to be disconnected before another one" do
      owner = signed_in(Office.new.email)
      keys = {clientId: FakePayPal::ID, secret: FakePayPal::SECRET}
      owner.send("/v1/connections/paypal", keys).first.should eq 200
      first, PAYPAL.account = PAYPAL.account, "PPOTHER"
      refusal(owner.send("/v1/connections/paypal", keys))[1].should eq "This is another account than Account #{first}. Disconnect that one first."
      owner.send("/v1/connections/paypal", method: "DELETE")[1]["revoked"].should be_false
      owner.send("/v1/connections/paypal", keys)[1]["account"].should eq "Account PPOTHER"
    end
  end

  describe "A connection" do
    around_each { |example| with_services { example.run } }

    it "is for owners of real companies" do
      office = Office.new
      tom = signed_in(office.add("Tom", AccessLevel::BOOKKEEPER)[1])
      keys = {clientId: FakePayPal::ID, secret: FakePayPal::SECRET}
      tom.send("/v1/connections/paypal", keys).first.should eq 403
      tom.send("/v1/connections/square/begin").first.should eq 403
      tom.send("/v1/connections/paypal", method: "DELETE").first.should eq 403
      Visitor.new.get("/v1/connections").first.should eq 401
      refused = Company.new.send("/v1/connections/paypal", keys)
      JSON.parse(refused.body)["error"]["message"].should eq "A sample company has nothing to connect."
      # Without an app, Square is not offered.
      ENV.delete("SQUARE_APP_ID")
      owner = signed_in(office.email)
      shown(owner, "square")["offered"].should be_false
      refusal(owner.send("/v1/connections/square/begin"))[1].should eq "Square is not set up here."
    end

    it "is not made by somebody who stops being an owner while the service is asked" do
      office = Office.new
      zoe, email = office.add("Zoe", AccessLevel::OWNER)
      visitor = signed_in(email)
      PAYPAL.meanwhile = ->(_asked : FakeService::Asked) { sql "UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = $2", office.org_id, zoe }
      visitor.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: FakePayPal::SECRET}).first.should eq 403
      shown(signed_in(office.email), "paypal")["status"].should eq "DISCONNECTED"
    ensure
      PAYPAL.meanwhile = nil
    end

    it "keeps its keys out of every answer and every row" do
      office = Office.new
      owner = signed_in(office.email)
      said = [owner.send("/v1/connections/finish", {state: begun(owner), code: SQUARE.allow})[1], owner.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: FakePayPal::SECRET})[1]]
      said << owner.get("/v1/connections")[1] << owner.get("/v1/books")[1]
      secrets = [SQUARE.tokens.last, "renewal-", FakePayPal::SECRET, FakePayPal::TOKEN, FakePayPal::ID, FakeSquare::SECRET]
      rows = everything_about(office.org_id)
      rows.should contain("Marsh Coffee")
      secrets.each do |secret|
        said.join(&.to_json).should_not contain(secret)
        rows.includes?(secret).should be_false
      end
    end
  end
end
