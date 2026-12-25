require "./spec_helper"
require "./support/exporting"

module Northstar::Specs
  private def self.refusal(answer : {Int32, JSON::Any}) : {Int32, String}
    {answer[0], answer[1]["error"]["message"].as_s}
  end

  LEDGERS.each do |ledger|
    describe "Entries for #{AccountingService::NAMES[ledger.service]}", tags: ledger.is_a?(FakeQuickBooks) ? "part4" : "part5" do
      around_each { |example| with_services { example.run } }

      it "go there once, unchanged, and add up to the same" do
        shop = Exporting.new(ledger).connect
        shop.work.should eq [2.minutes]
        ledger.journal.should be_empty
        sql "UPDATE job_outbox SET hand_over_at = now() + interval '2 minutes' WHERE org_id = $1", shop.office.org_id
        shop.start[0].should eq 200
        # Somebody is watching, so it does not wait for its turn.
        wait = DATABASE.with_connection(&.query_one("SELECT hand_over_at <= now() FROM job_outbox WHERE org_id = $1 AND kind = 'export'", shop.office.org_id, as: Bool))
        wait.should be_true
        shop.pay
        shop.work.should eq [2.minutes]
        {ledger.balances, ledger.journal.map(&.on).uniq!}.should eq({shop.ours, [Dates::WIRE.format(shop.today)]})
        ledger.journal.map(&.text).should eq ["NS-1", "NS-2"]
        shop.pay
        3.times { shop.work }
        {ledger.balances, ledger.journal.size}.should eq({shop.ours, 3})
        counts = shop.state["counts"]
        {counts["all"], counts["sent"], counts["refused"], counts["lastSentAt"]?.nil?}.should eq({3, 3, 0, false})
      end

      it "are looked for before they are sent again, whenever an answer was lost" do
        shop = Exporting.new(ledger).connect
        shop.start
        ledger.lost_after = 1
        shop.work.should eq [5.minutes]
        shop.row("je-1").status.sending?.should be_true
        # Too soon to look: the request may still be on its way.
        shop.work.should eq [2.minutes]
        ledger.journal.size.should eq 1
        shop.later(11)
        shop.work
        {ledger.journal.size, shop.row("je-1").outside_id}.should eq({1, ledger.journal.first.id})

        shop.pay
        ledger.lost_before = 1
        shop.work.should eq [5.minutes]
        ledger.journal.size.should eq 1
        shop.pay
        shop.work
        # The next one does not wait for it.
        ledger.journal.map(&.text).should eq ["NS-1", "NS-3"]
        shop.later(11)
        shop.work
        ledger.journal.map(&.text).should eq ["NS-1", "NS-3", "NS-2"]
        ledger.balances.should eq shop.ours
      end

      it "stay out with the reason when they are refused, and go when somebody tries again" do
        shop = Exporting.new(ledger).connect
        shop.start
        closed = true
        ledger.refuse { |entry| "December is closed there." if closed && entry.text == "NS-1" }
        shop.pay
        shop.work.should eq [2.minutes]
        ledger.journal.map(&.text).should eq ["NS-2"]
        unsent = shop.state["unsent"].as_a
        unsent.map(&.["id"]).should eq ["je-1"]
        {unsent[0]["reason"].as_s.includes?("December is closed there."), unsent[0]["refused"], unsent[0]["takenBack"]}.should eq({true, true, false})
        shop.visitor.get("/v1/books")[1]["exportTrouble"].should eq({"service" => ledger.service, "refused" => 1, "broken" => false})
        # Nothing is tried again by itself.
        shop.later(60)
        shop.work
        ledger.journal.size.should eq 1
        shop.try_again("je-1")[0].should eq 200
        shop.work
        shop.state["unsent"].as_a.size.should eq 1
        closed = false
        clerk = Visitor.new.tap(&.sign_in(shop.office.add("Ann", AccessLevel::BOOKKEEPER)[1]))
        shop.try_again(visitor: clerk)[0].should eq 200
        shop.work
        {ledger.balances, shop.state["unsent"].as_a.size, shop.visitor.get("/v1/books")[1]["exportTrouble"]?}.should eq({shop.ours, 0, nil})
        refusal(shop.try_again)[1].should eq "This was tried again already."
      end

      it "are sent by one worker at a time" do
        shop = Exporting.new(ledger).connect
        shop.pay
        shop.start
        results = Channel(Nil).new
        3.times do
          spawn { Exports::SendService.new(shop.office.org_id, shop.connection).call; results.send(nil) }
        end
        3.times { results.receive }
        {ledger.balances, ledger.journal.size}.should eq({shop.ours, 2})
        # One that stopped is waited for, but not for ever.
        shop.pay
        sql "UPDATE exports SET held_by = 'gone', held_until = now() + interval '1 minute' WHERE org_id = $1", shop.office.org_id
        shop.work
        ledger.journal.size.should eq 2
        sql "UPDATE exports SET held_until = now() - interval '1 second' WHERE org_id = $1", shop.office.org_id
        shop.work
        ledger.balances.should eq shop.ours
      end

      it "wait as long as the service says, and when it is silent" do
        shop = Exporting.new(ledger).connect
        shop.start
        ledger.busy = 1
        shop.work.should eq [90.seconds]
        shop.work.should eq [2.minutes]
        ledger.journal.size.should eq 1
      end

      it "stop when access ends, and go on where they stopped" do
        shop = Exporting.new(ledger).connect
        shop.start
        shop.work
        shop.pay
        ledger.lock_out
        if ledger.is_a?(FakeNetSuite)
          NETSUITE.certificate = nil
        else
          sql "UPDATE connections SET renew_at = now() - interval '1 minute' WHERE org_id = $1", shop.office.org_id
        end
        shop.work.should eq [nil]
        shop.connection.status.broken?.should be_true
        letters = shop.work_of("mail").select(&.key.starts_with?("reconnect-#{ledger.service}"))
        letters.size.should eq 1
        shop.books { |books| Letters.new(books).write(letters.first.input) }.as(Azu::Mail::Message).text.to_s.should contain("no entries of Office go there")
        shop.visitor.get("/v1/books")[1]["exportTrouble"]["broken"].as_bool.should be_true
        shop.sign_in[0].should eq 200
        shop.work
        {ledger.balances, ledger.journal.size}.should eq({shop.ours, 2})

        shop.visitor.send("/v1/connections/#{ledger.service}", method: "DELETE")[0].should eq 200
        shop.pay
        shop.work.should eq [nil]
        shop.sign_in[0].should eq 200
        shop.work
        {ledger.balances, ledger.journal.size, shop.state["firstDay"]}.should eq({shop.ours, 3, Dates::WIRE.format(shop.month)})
      end

      it "that take back another go where that one went" do
        shop = Exporting.new(ledger).connect
        shop.start
        shop.work
        other = ledger.add("Another income", ledger.accounts.find!(&.name.==("Sales Revenue (Northstar)")).kind, "SR2")
        shop.visitor.send("/v1/export/accounts/refresh")
        shop.match({"4010" => other.id})[0].should eq 200
        shop.visitor.command("/v1/invoices/i1/void", {reason: "Wrong", revision: shop.invoice.revision})[0].should eq 200
        shop.add_invoice("i2", price: 700)
        shop.work
        ledger.balances.should eq({"Accounts Receivable (Northstar)" => 1400, "Another income" => -1400})
      end

      it "of an account the company added wait until it is matched, and one retired unused asks for nothing" do
        shop = Exporting.new(ledger).connect
        shop.start
        shop.work
        shop.visitor.command("/v1/accounts", {code: "4030", name: "Repairs"})[0].should eq 200
        shop.visitor.command("/v1/accounts", {code: "65001", name: "Sampling costs"})[0].should eq 200
        shop.visitor.command("/v1/accounts/65001", {name: "Sampling costs", retired: true}, "PUT")[0].should eq 200
        listed = shop.state["accounts"].as_a.map(&.["account"].as_s)
        {listed.includes?("4030"), listed.includes?("65001")}.should eq({true, false})
        today = Dates::WIRE.format(shop.today)
        terms = {customerId: "c1", issueDate: today, dueDate: today, items: [{description: "Repair", quantity: 1, unitPrice: 500, account: "4030"}], taxBps: 0}
        shop.visitor.command("/v1/invoices/repair/finalize", {revision: 0, terms: terms})[0].should eq 200
        shop.work
        Books.view(shop.office.org_id) { |books| Exports::Trouble.of(books).try(&.unmatched) }.should eq 1
        other = ledger.add("Repairs there", ledger.accounts.find!(&.name.==("Sales Revenue (Northstar)")).kind, "RP2")
        shop.visitor.send("/v1/export/accounts/refresh")
        shop.match({"4030" => other.id})[0].should eq 200
        shop.work
        ledger.balances["Repairs there"].should eq -500
      end

      it "wait while an account that is new here has none there, and hold up no other" do
        shop = Exporting.new(ledger).connect
        shop.start
        shop.work
        sql "DELETE FROM export_accounts WHERE org_id = $1 AND account = '1015'", shop.office.org_id
        trouble = -> { Books.view(shop.office.org_id) { |books| Exports::Trouble.of(books).try(&.unmatched) } }
        trouble.call.should be_nil
        Books.change(shop.office.org_id) do |books|
          Transfers::MoveService.new(books, Transfers::FollowService::AGENT, books.now).call(Connections::PlaidTransfer::Moved.new("sweep-1", shop.today, 500_i64, "pending", nil))
        end
        shop.add_invoice("i2", price: 700)
        shop.work
        ledger.balances.has_key?("Money at Plaid (Northstar)").should be_false
        ledger.balances["Accounts Receivable (Northstar)"].should eq shop.ours["Accounts Receivable (Northstar)"]
        trouble.call.should eq 1
        shop.match({"1015" => ledger.accounts.find!(&.name.==("Money at Plaid (Northstar)")).id})[0].should eq 200
        shop.work
        {ledger.balances, trouble.call}.should eq({shop.ours, nil})
      end

      it "that may be there already stay with the accounts they were sent to" do
        shop = Exporting.new(ledger).connect
        shop.start
        ledger.lost_after = 1
        shop.work
        other = ledger.add("Another income", ledger.accounts.find!(&.name.==("Sales Revenue (Northstar)")).kind, "SR2")
        shop.visitor.send("/v1/export/accounts/refresh")
        shop.match({"4010" => other.id})[0].should eq 200
        shop.later(11)
        # Asking whether it is there does not work at first, which says nothing about where it went.
        ledger.busy = 1
        shop.work.should eq [90.seconds]
        shop.work
        shop.visitor.command("/v1/invoices/i1/void", {reason: "Wrong", revision: shop.invoice.revision})[0].should eq 200
        shop.work
        {ledger.balances, ledger.journal.size}.should eq({ {} of String => Int64, 2 })
      end

      it "do not wait for one that gets no answer" do
        shop = Exporting.new(ledger).connect
        shop.pay
        shop.start
        ledger.lost_before = 1
        shop.work.should eq [5.minutes]
        ledger.journal.map(&.text).should eq ["NS-2"]
        shop.later(11)
        shop.work
        ledger.balances.should eq shop.ours
      end

      it "stop at once when another company is connected meanwhile" do
        shop = Exporting.new(ledger).connect
        shop.pay
        shop.start
        ledger.refuse do |_|
          sql "UPDATE connections SET connected_at = connected_at + interval '1 minute' WHERE org_id = $1", shop.office.org_id
          nil
        end
        shop.work
        ledger.journal.map(&.text).should eq ["NS-1"]
      end

      it "do not go alone when what they take back was refused" do
        shop = Exporting.new(ledger).connect
        shop.start
        ledger.refuse { |entry| "Closed." if entry.text == "NS-1" }
        shop.work
        shop.visitor.command("/v1/invoices/i1/void", {reason: "Wrong", revision: shop.invoice.revision})[0].should eq 200
        shop.work
        ledger.journal.should be_empty
        {shop.state["counts"]["refused"], shop.state["counts"]["held"]}.should eq({1, 1})
        {shop.state["unsent"][0]["takenBack"], shop.visitor.get("/v1/books")[1]["exportTrouble"]?}.should eq({true, nil})
        ledger.refuse { nil }
        shop.try_again
        2.times { shop.work }
        {ledger.balances, ledger.journal.size}.should eq({shop.ours, 2})
      end

      it "are for one company there" do
        shop = Exporting.new(ledger).connect
        shop.start
        shop.work
        first = ledger.journal.dup
        ledger.begin
        ledger.refuse { |_| "Nothing goes here." }
        # Another company does not take the place of this one.
        refusal(shop.sign_in)[1].should contain("another account")
        shop.visitor.send("/v1/connections/#{ledger.service}", method: "DELETE")
        shop.connect
        shop.work
        {shop.state["firstDay"]?, shop.state["counts"]?, ledger.journal.size, first.size}.should eq({nil, nil, 0, 1})
      end

      it "leave no key where anybody can read it" do
        shop = Exporting.new(ledger).connect
        keys = Sealed.open(shop.connection.sealed_keys.to_s, "connection #{shop.office.org_id} #{ledger.service}")
        secrets = Hash(String, String).from_json(keys).values.select(&.size.>(20))
        secrets.should_not be_empty
        seen = everything_about(shop.office.org_id) + shop.state.to_json + shop.visitor.get("/v1/connections")[1].to_json
        secrets.reject { |secret| secret.in?(FakeNetSuite::CLIENT_ID, FakeNetSuite::CERTIFICATE_ID) }.each { |secret| seen.should_not contain(secret) }
        seen.should_not contain("PRIVATE KEY")
        shop.visitor.send("/v1/connections/#{ledger.service}", method: "DELETE")
        shop.connection.sealed_keys.should be_nil
      end
    end
  end
end
