require "./spec_helper"
require "./support/exporting"

module Northstar::Specs
  private def self.refusal(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  private def self.with_cash(first : Day)
    balance = [{account: "3010", amount: 900_00}]
    {opening: {start: Dates::WIRE.format(first), bank: 900_00, nextInvoice: 5000, invoices: [] of String, bills: [] of String, balances: balance}}
  end

  private def self.expire(shop : Exporting) : Nil
    sql "UPDATE connections SET renew_at = now() - interval '1 minute' WHERE org_id = $1", shop.office.org_id
  end

  describe "Connecting accounting software", tags: "part3" do
    around_each { |example| with_services { example.run } }

    it "asks QuickBooks and Xero for no more than it needs" do
      shop = Exporting.new(QUICKBOOKS)
      address = URI.parse(shop.visitor.send("/v1/connections/quickbooks/begin")[1]["address"].as_s)
      query = URI::Params.parse(address.query.to_s)
      {address.path, query["scope"], query["redirect_uri"], query["client_id"]}.should eq({"/connect/oauth2", "com.intuit.quickbooks.accounting", "#{Letters.address}/connect", "qb-spec"})
      address = URI.parse(shop.visitor.send("/v1/connections/xero/begin")[1]["address"].as_s)
      query = URI::Params.parse(address.query.to_s)
      {address.path, query["scope"], query["client_id"]}.should eq({"/identity/connect/authorize", "offline_access accounting.manualjournals accounting.settings", "xero-spec"})
      ENV.delete("XERO_APP_SECRET")
      offered = shop.visitor.get("/v1/connections")[1].as_a.to_h { |one| {one["service"].as_s, one["offered"].as_bool} }
      offered.select("quickbooks", "xero", "netsuite").should eq({"quickbooks" => true, "xero" => false, "netsuite" => true})
    end

    LEDGERS.each do |ledger|
      it "refuses a company in #{AccountingService::NAMES[ledger.service]} that keeps its books in another currency" do
        shop = Exporting.new(ledger)
        ledger.currency = "CAD"
        XERO.tenants.map! { |id, name, _| {id, name, "CAD"} }
        refusal(shop.sign_in)[1].should start_with("Northstar keeps its books in US dollars")
        shop.books(&.accounting_connection).should be_nil
      end
    end

    it "believes the company QuickBooks lets us see, not the one the browser names" do
      shop = Exporting.new(QUICKBOOKS)
      refusal(shop.sign_in(realm: "999"))[0].should eq 422
      refusal(shop.sign_in(realm: "1/../2"))[1].should start_with("QuickBooks did not say which company")
      shop.books(&.connections).should be_empty
      # Giving access back ends it for everybody at that company, and nobody knows which one this was.
      QUICKBOOKS.asked_for("/v2/oauth2/tokens/revoke").should be_empty
    end

    it "lets somebody choose when Xero shows several companies, and remembers which" do
      shop = Exporting.new(XERO)
      XERO.tenants << {"tenant-2", "Marsh Bakery", "USD"} << {"tenant-3", "Marsh Canada", "CAD"}
      _, connection = shop.sign_in
      {connection["status"], connection["places"].as_a.map(&.["name"])}.should eq({"CHOOSING", ["Marsh Coffee", "Marsh Bakery"]})
      {shop.state["live"], shop.state["company"]}.should eq({false, "Xero"})
      shop.visitor.send("/v1/connections/xero/place", {placeId: "tenant-3", revision: connection["revision"]})[0].should eq 422
      shop.visitor.send("/v1/connections/xero/place", {placeId: "tenant-2", revision: connection["revision"]})[0].should eq 200
      shop.visitor.send("/v1/export/accounts/refresh")[1]["company"].should eq "Marsh Bakery"
      XERO.asked_for("/api.xro/2.0/Accounts").last.headers["xero-tenant-id"].should eq "tenant-2"
      # A colleague signs in again after access was lost. It is still the same company.
      sql "UPDATE connections SET status = 'BROKEN', problem = 'x' WHERE org_id = $1", shop.office.org_id
      XERO.person = "user-2"
      connection = shop.sign_in[1]
      {connection["status"], connection["place"]}.should eq({"CONNECTED", "Marsh Bakery"})
      XERO.tenants.reject! { |id, _, _| id == "tenant-2" }
      refusal(shop.sign_in)[1].should contain("another account")
    end

    it "is for one at a time, and only for an owner" do
      shop = Exporting.new(QUICKBOOKS)
      shop.sign_in[0].should eq 200
      refusal(shop.visitor.send("/v1/connections/xero/begin"))[1].should eq "Marsh Coffee is connected already. Disconnect it first."
      refusal(shop.visitor.send("/v1/connections/netsuite/certificate"))[0].should eq 422
      refused_by("one_accounting_at_a_time") do
        sql <<-SQL, shop.office.org_id
          INSERT INTO connections (org_id, service, account_id, account_name, places, sealed_keys, status, connected_by, connected_at, began_at, revision)
          SELECT org_id, 'xero', account_id, account_name, places, sealed_keys, status, connected_by, connected_at, began_at, revision FROM connections WHERE org_id = $1
          SQL
      end
      clerk = Visitor.new.tap(&.sign_in(shop.office.add("Ann", AccessLevel::BOOKKEEPER)[1]))
      %w[/v1/connections/xero/begin /v1/connections/netsuite/certificate /v1/export/accounts/refresh].each { |path| clerk.send(path)[0].should eq 403 }
      clerk.send("/v1/export/accounts/create", {accounts: ["4010"]})[0].should eq 403
      clerk.command("/v1/export/start", {from: "2026-12-01", revision: 1})[0].should eq 403
      clerk.command("/v1/export/accounts", {matches: [{account: "4010", outsideId: "1"}], revision: 1})[0].should eq 403
      viewer = Visitor.new.tap(&.sign_in(shop.office.add("Vic", AccessLevel::VIEWER)[1]))
      viewer.get("/v1/export")[0].should eq 200
      viewer.command("/v1/export/retry")[0].should eq 403
      refusal(shop.visitor.send("/v1/connections/quickbooks/refresh"))[0].should eq 404
    end

    it "shows another company here nothing" do
      shop = Exporting.new(QUICKBOOKS).connect
      shop.start
      shop.work
      stranger = Exporting.new(QUICKBOOKS)
      stranger.state.as_h.keys.should_not contain("service")
      refusal(stranger.try_again("je-1"))[1].should eq "No accounting software is connected."
      stranger.work.should be_empty
      stranger.connect.state["counts"]?.should be_nil
      # The same company there, for two companies here: each entry is known by whose it is.
      stranger.start
      stranger.work
      QUICKBOOKS.journal.map(&.text).should eq ["NS-1", "NS-1"]
      stranger.visitor.send("/v1/connections/quickbooks", method: "DELETE")[1]["shared"].should be_true
      QUICKBOOKS.asked_for("/v2/oauth2/tokens/revoke").should be_empty
    end
  end

  describe "Keys that end", tags: "part3" do
    around_each { |example| with_services { example.run } }

    [QUICKBOOKS, XERO].each do |ledger|
      it "are renewed once at #{AccountingService::NAMES[ledger.service]}, however many need them" do
        shop = Exporting.new(ledger).connect
        path = ledger.is_a?(FakeXero) ? "/connect/token" : "/oauth2/v1/tokens/bearer"
        expire(shop)
        old, before = shop.connection, ledger.asked_for(path).size
        ledger.meanwhile = ->(asked : FakeService::Asked) { sleep 0.1.seconds if asked.path == path; nil }
        results = Channel(String).new
        4.times do
          spawn do
            results.send(Connections.accounting(shop.office.org_id, old).accounts.size.to_s)
          rescue ex
            results.send(ex.message.to_s)
          end
        end
        Array.new(4) { results.receive }.uniq!.should eq [ledger.accounts.size.to_s]
        (ledger.asked_for(path).size - before).should eq 1
        shop.connection.live?.should be_true
      end

      it "stay as they were when #{AccountingService::NAMES[ledger.service]} is silent" do
        shop = Exporting.new(ledger).connect
        shop.start
        expire(shop)
        ledger.failures = 1
        shop.work.should eq [5.minutes]
        shop.connection.live?.should be_true
        shop.work
        ledger.balances.should eq shop.ours
      end
    end

    it "are kept alive when there is nothing to send" do
      shop = Exporting.new(XERO).connect
      before = XERO.asked_for("/connect/token").size
      expire(shop)
      shop.work
      XERO.asked_for("/connect/token").size.should eq before
      sql "UPDATE connections SET renew_at = now() - interval '2 days' WHERE org_id = $1", shop.office.org_id
      shop.work
      XERO.asked_for("/connect/token").size.should eq before + 1
    end
  end

  describe "The accounts an export goes to", tags: "part3" do
    around_each { |example| with_services { example.run } }

    it "are suggested, chosen, and fit" do
      shop = Exporting.new(QUICKBOOKS)
      shop.sign_in
      state = shop.visitor.send("/v1/export/accounts/refresh")[1]
      suggested = state["accounts"].as_a.compact_map { |row| row["suggestedId"]?.try { |id| {row["account"].as_s, id.as_s} } }.to_h
      suggested.should eq({"1010" => "35", "1040" => "81", "4010" => "79", "5020" => "8"})
      state["choices"].as_a.find!(&.["id"].== "84")["barred"].should eq "Its lines need a customer in QuickBooks"
      refusal(shop.match({"1020" => "84"}))[1].should start_with("Accounts Receivable cannot go to Accounts Receivable (A/R)")
      refusal(shop.match({"4010" => "35"}))[1].should eq "Sales Revenue is about revenue and spending, and Checking is not."
      refusal(shop.match({"4010" => "12345"}))[1].should contain("not there any more")
      refusal(shop.match({"9999" => "35"}))[1].should eq "There is no account 9999."
      shop.match({"1010" => "35", "4010" => "79"})[0].should eq 200
      shop.match({"1010" => nil})[0].should eq 200
      shop.state["accounts"].as_a.select(&.["outsideId"]?).map(&.["account"]).should eq ["4010"]
      refusal(shop.match({"1010" => "35"}, revision: 1))[0].should eq 409
      refusal(shop.start)[1].should eq "Choose an account for Cash and 26 more first."
    end

    it "are made there once, whatever happens in between" do
      shop = Exporting.new(XERO)
      shop.sign_in
      codes = Chart::ACCOUNTS.map(&.code)
      XERO.failures = 0
      made = 0
      XERO.meanwhile = ->(asked : FakeService::Asked) do
        XERO.failures = 1 if asked.method == "PUT" && (made += 1) == 5
        nil
      end
      refusal(shop.visitor.send("/v1/export/accounts/create", {accounts: codes}))[1].should eq "Xero did not answer. Try again in a moment."
      XERO.accounts.count(&.name.ends_with?("(Northstar)")).should eq 4
      status, state = shop.visitor.send("/v1/export/accounts/create", {accounts: codes})
      {status, state["accounts"].as_a.count(&.["outsideId"]?), XERO.accounts.count(&.name.ends_with?("(Northstar)"))}.should eq({200, 28, 28})
      XERO.accounts.find!(&.name.== "Accounts Receivable (Northstar)").code.should eq "NS1020"
    end

    it "are not made where Northstar may not" do
      shop = Exporting.new(NETSUITE)
      shop.sign_in[0].should eq 200
      refusal(shop.visitor.send("/v1/export/accounts/create", {accounts: ["4010"]}))[1].should eq "Accounts in NetSuite have to be made there."
    end

    it "are found at Xero when somebody gives them another code" do
      shop = Exporting.new(XERO).connect
      shop.start
      sales = XERO.accounts.find!(&.name.== "Sales Revenue (Northstar)")
      XERO.rename(sales.id, "777")
      XERO.rename("acc-469", sales.code)
      shop.work
      XERO.balances.should eq shop.ours
      XERO.accounts.reject!(&.id.== sales.id)
      shop.add_invoice("i2")
      shop.work
      shop.state["unsent"][0]["reason"].should eq "An account you chose is not in Xero any more, or was archived. Make it active again there, or choose another one."
    end
  end

  describe "The month an export begins with", tags: "part3" do
    around_each { |example| with_services { example.run } }

    it "is one of the books, and can only become an earlier one" do
      shop = Exporting.new(QUICKBOOKS)
      shop.visitor.command("/v1/opening", with_cash(shop.month(2)))[0].should eq 200
      shop.add_invoice("old", price: 500, on: shop.month(2) + 4.days)
      shop.connect
      shop.state["months"].should eq [0, 1, 2].map { |back| Dates::WIRE.format(shop.month(back)) }
      {shop.month(3), shop.month(-1), shop.month + 1.day}.each { |day| refusal(shop.start(day))[1].should eq "Choose one of the months in the list." }
      shop.start[0].should eq 200
      shop.work
      {QUICKBOOKS.journal.size, QUICKBOOKS.balances}.should eq({1, shop.ours})
      # Posted now, for a day that is not covered.
      sleep 1.1.seconds
      shop.add_invoice("late", price: 300, on: shop.month(1) + 1.day)
      shop.work
      {QUICKBOOKS.journal.size, shop.state["counts"]["early"]}.should eq({1, 1})
      shop.start(shop.month(2))[0].should eq 200
      shop.work
      {QUICKBOOKS.journal.size, QUICKBOOKS.balances, shop.state["counts"]["early"]}.should eq({3, {"Accounts Receivable (Northstar)" => 4600, "Sales Revenue (Northstar)" => -4600}, 0})
      refusal(shop.start)[1].should contain("Only an earlier month can be chosen.")
    end

    it "takes opening balances along only if somebody says so" do
      shop = Exporting.new(QUICKBOOKS)
      opening = with_cash(shop.month)
      status, answer = shop.visitor.command("/v1/opening", opening)
      {status, answer["error"]?}.should eq({200, nil})
      shop.connect
      shop.start[0].should eq 200
      shop.work
      QUICKBOOKS.journal.map(&.text).should eq ["NS-1"]
      shop.start(opening: true)[0].should eq 200
      shop.work
      {QUICKBOOKS.journal.size, QUICKBOOKS.balances["Cash (Northstar)"]}.should eq({2, 90_000})
      refusal(shop.start)[1].should eq "The opening balances were sent already."
    end

    it "keeps an entry with the one that takes it back when they go in the other order" do
      shop = Exporting.new(QUICKBOOKS)
      shop.visitor.command("/v1/opening", with_cash(shop.month(1)))[0].should eq 200
      shop.add_invoice("old", price: 500, on: shop.month(1) + 1.day)
      shop.connect
      shop.start
      shop.visitor.command("/v1/invoices/old/void", {reason: "Wrong", revision: shop.invoice("old").revision})[0].should eq 200
      shop.work
      other = QUICKBOOKS.add("Another income", "Income")
      shop.visitor.send("/v1/export/accounts/refresh")
      shop.match({"4010" => other.id})[0].should eq 200
      shop.start(shop.month(1))[0].should eq 200
      shop.work
      {QUICKBOOKS.journal.size, QUICKBOOKS.balances}.should eq({3, {"Accounts Receivable (Northstar)" => 3000, "Sales Revenue (Northstar)" => -3000}})
    end

    it "says so when a refused entry was taken back in another month" do
      shop = Exporting.new(QUICKBOOKS)
      shop.visitor.command("/v1/opening", with_cash(shop.month(1)))[0].should eq 200
      shop.add_invoice("old", price: 500, on: shop.month(1) + 1.day)
      shop.connect
      shop.start(shop.month(1))
      QUICKBOOKS.refuse { |entry| "Closed." if entry.on < Dates::WIRE.format(shop.month) }
      shop.work
      shop.visitor.command("/v1/invoices/old/void", {reason: "Wrong", revision: shop.invoice("old").revision})[0].should eq 200
      shop.work
      unsent = shop.state["unsent"][0]
      {unsent["takenBack"], unsent["takenBackOn"]}.should eq({false, Dates::WIRE.format(shop.today)})
      shop.visitor.get("/v1/books")[1]["exportTrouble"]["refused"].should eq 1
    end

    it "leaves out what takes back opening balances that were left out, and says so" do
      shop = Exporting.new(QUICKBOOKS)
      opening = with_cash(shop.month)
      shop.visitor.command("/v1/opening", opening)[0].should eq 200
      shop.connect
      shop.start
      sleep 1.1.seconds
      shop.visitor.command("/v1/opening/take-back")[0].should eq 200
      shop.work
      {QUICKBOOKS.journal.map(&.text), shop.state["counts"]["early"]}.should eq({["NS-1"], 1})
    end
  end

  describe "NetSuite", tags: "part3" do
    around_each { |example| with_services { example.run } }

    it "is reached at its own address, and nowhere else" do
      shop = Exporting.new(NETSUITE)
      ["https://evil.example", "https://1.suitetalk.api.netsuite.com.evil.example", "https://a@1.suitetalk.api.netsuite.com", "http://1.suitetalk.api.netsuite.com", "https://1.app.netsuite.com"].each do |address|
        refusal(shop.certify(address))[1].should start_with("This is not the address NetSuite shows as SuiteTalk.")
      end
      NETSUITE.asked.should be_empty
      refusal(shop.certify(client: "another"))[1].should start_with("NetSuite does not accept the certificate, the client ID or the certificate ID.")
      shop.certify(" #{NETSUITE.address.upcase}/ ")[0].should eq 200
    end

    it "shows the same certificate until it is used, and never the key" do
      shop = Exporting.new(NETSUITE)
      first = shop.visitor.send("/v1/connections/netsuite/certificate")[1]
      first.as_h.keys.sort!.should eq ["certificate", "endsOn"]
      shop.visitor.send("/v1/connections/netsuite/certificate")[1].should eq first
      shop.certify[0].should eq 200
      shop.books(&.certificate).should be_nil
      # While it is connected, a new one can take its place.
      second = shop.visitor.send("/v1/connections/netsuite/certificate")[1]
      second.should_not eq first
      shop.certify[1]["status"].should eq "CONNECTED"
    end

    it "asks for the subsidiary these books are for" do
      shop = Exporting.new(NETSUITE)
      NETSUITE.subsidiaries << {"1", "Parent", "USD"} << {"2", "Canada", "CAD"} << {"3", "Roastery", "USD"}
      connection = shop.sign_in[1]
      connection["places"].as_a.map(&.["name"]).should eq ["Parent", "Roastery"]
      shop.visitor.send("/v1/connections/netsuite/place", {placeId: "3", revision: connection["revision"]})[0].should eq 200
      shop.visitor.send("/v1/export/accounts/refresh")
      shop.match(shop.state["accounts"].as_a.to_h { |row| {row["account"].as_s, row["suggestedId"].as_s} })[0].should eq 200
      shop.start
      shop.work
      sent = NETSUITE.asked_for("/services/rest/record/v1/journalEntry").last.json
      {sent["subsidiary"]["id"], sent["externalId"].as_s.matches?(/\Anorthstar-[0-9a-f]{16}-1\z/), NETSUITE.balances}.should eq({"3", true, shop.ours})
      # Without them it would look like another company, and everything would go there again.
      NETSUITE.subsidiaries.clear
      refusal(shop.sign_in)[1].should contain("does not show its subsidiaries any more")
      shop.connection.place_id.should eq "3"
    end

    it "warns the owners a month before the certificate ends, once" do
      shop = Exporting.new(NETSUITE)
      shop.sign_in
      shop.books { |books| Reminders.new(books).plan }
      shop.work_of("mail").count(&.key.starts_with?("certificate-")).should eq 0
      sql "UPDATE connections SET renew_at = now() + interval '20 days' WHERE org_id = $1", shop.office.org_id
      2.times { shop.books { |books| Reminders.new(books).plan } }
      letters = shop.work_of("mail").select(&.key.starts_with?("certificate-"))
      letters.size.should eq 1
      shop.books { |books| Letters.new(books).write(letters.first.input) }.as(Azu::Mail::Message).subject.should start_with("The certificate for NetSuite ends on")
      shop.visitor.get("/v1/books")[1]["exportTrouble"]["endsOn"].should eq Dates::WIRE.format(Dates.of(Azu::Clock.now + 20.days))
    end
  end

  describe "A signing key", tags: "part3" do
    it "signs what its certificate confirms, however short the numbers are" do
      NETSUITE.begin
      key = SigningKey.read(SigningKey.generate.pem)
      certificate = key.certificate("Northstar", Time.utc, Time.utc + 700.days)
      certificate.should start_with("-----BEGIN CERTIFICATE-----")
      signatures = Array.new(600) { |index| key.sign("text #{index}") }
      signatures.all? { |signature| signature.size == 64 }.should be_true
      # About one in 128 begins with a zero, which the form of OpenSSL leaves out.
      short = signatures.index! { |signature| signature[0] == 0 || signature[32] == 0 }
      [0, short].each { |index| NETSUITE.confirms?(certificate, "text #{index}", signatures[index]).should be_true }
      NETSUITE.confirms?(certificate, "another text", signatures[0]).should be_false
    end
  end

  describe "What was sent", tags: "part3" do
    around_each { |example| with_services { example.run } }

    it "stays sent, whatever a program with a bug does" do
      shop = Exporting.new(QUICKBOOKS).connect
      shop.start
      shop.work
      refused_by("sent_is_permanent") { sql "UPDATE exported_entries SET status = 'SENDING' WHERE org_id = $1", shop.office.org_id }
      refused_by("sent_is_permanent") { sql "DELETE FROM exported_entries WHERE org_id = $1", shop.office.org_id }
      refused_by("exported_entries_pkey") { sql "INSERT INTO exported_entries SELECT * FROM exported_entries WHERE org_id = $1", shop.office.org_id }
    end
  end

  describe "The journal as a file", tags: "part3" do
    it "is the one the interface writes" do
      company = Company.new
      response = company.get("/v1/entries/file?from=2026-10-01&to=2026-12-31")
      response.body.should eq File.read("#{__DIR__}/fixtures/journal.csv")
    end

    it "has every line of a span, for a spreadsheet that runs nothing" do
      shop = Billing.new
      shop.visitor.command("/v1/customers", {id: "c2", name: "=HYPERLINK(\"x\")", termsDays: 30, email: nil})
      today = Time.utc.to_s("%F")
      response = shop.visitor.client.get("/v1/entries/file?from=#{today}&to=#{today}")
      {response.status_code, response.headers["Content-Type"]}.should eq({200, "text/csv; charset=utf-8"})
      rows = CSV.parse(response.body)
      rows[0].should eq Entries::FileService::HEAD
      rows[1..].map { |row| row[0..5] }.should eq [[today, "1", "1020", "Accounts Receivable", "30.00", ""], [today, "1", "4010", "Sales Revenue", "", "30.00"]]
      shop.visitor.get("/v1/entries/file?from=2020-01-01&to=2026-01-01")[0].should eq 422
      shop.visitor.get("/v1/entries/file?from=x&to=2026-01-01")[0].should eq 422
    end
  end
end
