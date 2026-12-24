require "./spec_helper"
require "./support/shop"

# From the link of an invoice to the payout at the bank, with a service that does not always behave.
module Northstar::Specs
  private def self.charge(id : String, gross : Int64, fee : Int64) : {String, Int64, Int64, Hash(String, String)}
    {"CHARGE", gross, fee, {"payment_id" => id}}
  end

  describe "Paying an invoice with Square" do
    around_each do |example|
      SQUARE.clear
      with_services { example.run }
      SQUARE.failures, SQUARE.meanwhile, SQUARE.page = 0, nil, 100
    end

    it "takes the whole amount due, and records it for whoever comes back or not" do
      shop = Shop.new
      Visitor.new.send("/v1/shared-invoices/look", {token: shop.token})[1]["services"].should eq ["square"]
      status, answer = shop.pay
      {status, answer["address"].as_s.starts_with?("https://square.link/")}.should eq({200, true})
      page = SQUARE.links.values.last
      {page["amount"], page["name"], page["back"].as_s.ends_with?("/i?paid=square")}.should eq({3000, "Invoice 1001 from Office", true})
      # Nothing that opens the invoice is told to Square.
      SQUARE.asked.none?(&.body.includes?(shop.token)).should be_true
      # Twice the same page, and nothing is recorded before somebody paid.
      shop.pay[1].should eq answer
      shop.confirm["paper"]["due"].should eq 3000
      shop.watch.should eq [10.seconds]
      SQUARE.pay
      confirmed = shop.confirm
      {confirmed["paper"]["due"], confirmed["services"]}.should eq({0, [] of String})
      shop.watch.compact.should be_empty
      shop.confirm
      payment = shop.invoice.payments.first
      {shop.invoice.payments.size, payment.amount, payment.service, payment.fee}.should eq({1, 3000, "square", nil})
      {shop.balance("1030"), shop.problems}.should eq({3000, [] of String})

      other = Shop.new
      other.paid
      other.watch.compact.should be_empty
      other.invoice.due.should eq 0
    end

    it "follows a payment to the bank, with its fee" do
      shop = Shop.new
      id = shop.paid
      shop.watch
      shop.sync.should eq [1.hour]
      shop.invoice.payments.first.fee.should be_nil
      sql "UPDATE organizations SET auto_match = true WHERE id = $1", shop.office.org_id
      SQUARE.charge(id, 117)
      shop.sync
      shop.invoice.payments.first.fee.should eq 117
      SQUARE.pay_out([charge(id, 3000, 117)])
      2.times { shop.sync }
      {shop.payout.amount, shop.books(&.waiting_payouts).size, shop.movements.size}.should eq({2883, 1, 0})
      line = BankLine.new(id: "square-paid", on: Dates.of(Time.utc), amount: 2883, description: "Square Inc", match: nil, revision: 1)
      Books.change(shop.office.org_id, &.add_bank_line(line))
      match = shop.work_of("match").first
      BankMatching.perform(match)
      shop.books(&.waiting_payouts).should be_empty
      {"1010", "1030", "5030"}.map { |account| shop.balance(account) }.should eq({2883, 0, 117})
      shop.problems.should be_empty
    end

    it "lets two customers, the browser and the worker come at once, and records one payment" do
      shop = Shop.new
      answers = Channel({Int32, JSON::Any}).new
      4.times { spawn { answers.send(shop.pay) } }
      Array.new(4) { answers.receive }.map(&.[1]["address"]).uniq!.size.should eq 1
      SQUARE.links.size.should eq 1
      SQUARE.pay
      finished = Channel(Nil).new
      4.times { spawn { shop.confirm; finished.send(nil) } }
      2.times { spawn { shop.watch; finished.send(nil) } }
      6.times { finished.receive }
      {shop.invoice.payments.size, shop.movements.size, shop.balance("1030")}.should eq({1, 0, 3000})
    end

    it "finishes a try that broke off before the answer came" do
      shop = Shop.new
      SQUARE.failures = 1
      status, answer = shop.pay
      {status, answer["error"]["message"]}.should eq({422, "Square did not answer. Try again in a moment."})
      shop.pay[0].should eq 200
      SQUARE.asked_for("/v2/online-checkout/payment-links").map(&.json["idempotency_key"]).uniq!.size.should eq 1
    end

    it "closes the page when the invoice is paid another way, voided or changed" do
      shop = Shop.new
      shop.pay
      shop.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      shop.watch.compact.should be_empty
      SQUARE.closed?.should be_true
      shop.pay[0].should eq 422

      shop.add_invoice("i2")
      shop.pay(shop.link("i2"))
      today = Time.utc.to_s("%F")
      shop.visitor.command("/v1/invoices/i2/payments", {revision: 1, amount: 1000, on: today})[0].should eq 200
      first = SQUARE.links.keys.last
      shop.pay(shop.link("i2"))
      SQUARE.links.values.last["amount"].should eq 2000
      shop.watch
      {SQUARE.closed?(first), SQUARE.closed?}.should eq({true, false})
    end

    it "believes that a page is closed only when its order is over" do
      shop = Shop.new
      shop.pay
      SQUARE.stubborn = ["page"]
      shop.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      shop.watch.compact.should be_empty
      SQUARE.closed?.should be_true

      shop.add_invoice("i2")
      shop.pay(shop.link("i2"))
      SQUARE.stubborn = ["page", "order"]
      shop.visitor.command("/v1/invoices/i2/void", {revision: 1})[0].should eq 200
      shop.watch.compact.should_not be_empty
      # It holds up nothing else.
      shop.sync.should eq [1.hour]
      SQUARE.pay
      shop.watch.compact.should be_empty
      shop.movements.map { |one| {one.kind, one.amount, one.invoice_id} }.should eq [{MovementKind::PAYMENT, 3000, "i2"}]
    end

    it "offers no return for giving back a payment that never counted" do
      shop = Shop.new
      id = shop.paid
      shop.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      shop.watch
      SQUARE.refund(id, 3000)
      shop.sync
      shop.movements.map { |one| {one.kind, one.amount, one.invoice_id} }.should eq [{MovementKind::PAYMENT, 3000, "i1"}, {MovementKind::REFUND, -3000, nil}]
      shop.visitor.command("/v1/movements/#{shop.movements.last.id}/post", {revision: 1, how: {kind: "return"}})[0].should eq 422
    end

    it "leaves a payment that came too late to a person" do
      shop = Shop.new
      shop.paid
      shop.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      shop.watch
      shop.confirm
      late = shop.movements
      late.map { |one| {one.kind, one.amount, one.invoice_id, one.undecided?} }.should eq [{MovementKind::PAYMENT, 3000, "i1", true}]
      {shop.balance("1030"), shop.problems}.should eq({0, [] of String})
    end

    it "takes the changed invoice into account while Square still thinks" do
      shop = Shop.new
      SQUARE.meanwhile = ->(asked : FakeService::Asked) do
        if asked.path.ends_with?("payment-links") && asked.method == "POST"
          SQUARE.meanwhile = nil
          shop.visitor.command("/v1/invoices/i1/void", {revision: 1})
        end
        nil
      end
      shop.pay[0].should eq 409
      shop.watch
      SQUARE.closed?.should be_true
    end

    it "waits while a payment is not certain, and forgets one that failed" do
      shop = Shop.new
      shop.pay
      id = SQUARE.pay(status: "APPROVED")
      shop.watch.should eq [10.seconds]
      # Nobody is asked to pay twice meanwhile.
      shown = shop.confirm
      {shop.invoice.due, shown["confirming"], shown["services"]}.should eq({3000, true, [] of String})
      shop.pay[0].should eq 422
      SQUARE.settle(id, "FAILED")
      shop.watch.should eq [10.seconds]
      shop.confirm["services"].should eq ["square"]
      SQUARE.pay
      shop.watch
      shop.invoice.due.should eq 0
    end

    it "gives up a page after a week, and asks less and less until then" do
      shop = Shop.new
      shop.pay
      { {30.minutes, 1.minute}, {5.hours, 10.minutes}, {3.days, 1.hour} }.each do |age, pause|
        sql "UPDATE checkouts SET started_at = now() - make_interval(secs => $2) WHERE org_id = $1", shop.office.org_id, age.total_seconds
        shop.watch.should eq [pause]
      end
      sql "UPDATE checkouts SET started_at = now() - interval '8 days' WHERE org_id = $1", shop.office.org_id
      shop.watch.should eq [nil]
      SQUARE.closed?.should be_true
    end

    it "explains a payout to the cent: refunds, disputes, fees, and what the shop sold" do
      shop = Shop.new
      SQUARE.page = 2
      id = shop.paid
      refund = SQUARE.refund(id, 1000)
      SQUARE.refund(id, 500, status: "PENDING")
      SQUARE.refund("a stranger's payment", 700)
      shop.sync
      shop.movements.map { |one| {one.kind, one.amount, one.invoice_id} }.should eq [{MovementKind::REFUND, -1000, "i1"}]
      SQUARE.pay_out([
        charge(id, 3000, 117), {"REFUND", -1000_i64, -10_i64, {"payment_id" => id, "refund_id" => refund}},
        charge("counter-1", 5000, 160), charge("counter-2", 700, 48), {"DISPUTE", -3000_i64, 0_i64, {"payment_id" => id}},
        {"DEPOSIT_FEE", -50_i64, 0_i64, {} of String => String}, {"SQUARE_CAPITAL_PAYMENT", -400_i64, 0_i64, {} of String => String},
      ])
      2.times { shop.sync }
      shop.movements.map { |one| {one.kind, one.amount, one.fee, one.undecided?} }.should eq [
        {MovementKind::REFUND, -1000, -10, true}, {MovementKind::DISPUTE, -3000, 0, true}, {MovementKind::FEE, 0, 50, false}, {MovementKind::OTHER, 5300, 208, true},
      ]
      shop.payout.amount.should eq 3935
      shop.problems.should be_empty
    end

    it "sends what the bank gave back out again with the next payout" do
      shop = Shop.new
      id = shop.paid
      first = SQUARE.pay_out([charge(id, 3000, 117)])
      shop.sync
      SQUARE.fail(first)
      shop.sync
      shop.books(&.waiting_payouts).should be_empty
      SQUARE.pay_out([{"RETURNED_PAYOUT", 2883_i64, 0_i64, {} of String => String}, charge("counter", 1000, 40)])
      shop.sync
      {shop.payout.amount, shop.books { |books| books.payments_in(books.waiting_payouts.first).size }}.should eq({3843, 1})
      shop.movements.map { |one| {one.kind, one.amount, one.fee} }.should eq [{MovementKind::OTHER, 1000, 40}]
      shop.problems.should be_empty
    end

    it "takes money back when refunds are more than sales" do
      shop = Shop.new
      id = shop.paid
      SQUARE.pay_out([charge(id, 3000, 117)])
      shop.sync
      SQUARE.pay_out([{"REFUND", -3000_i64, 0_i64, {"payment_id" => id, "refund_id" => "r-1"}}])
      shop.sync
      shop.books(&.waiting_payouts).map(&.amount).should eq [2883, -3000]
      shop.problems.should be_empty
    end

    it "loses nothing in an outage, and writes nothing by halves" do
      shop = Shop.new
      id = shop.paid
      shop.watch
      SQUARE.pay_out([charge(id, 3000, 117)])
      # The last thing it asks for fails.
      SQUARE.meanwhile = ->(asked : FakeService::Asked) { SQUARE.failures = 1 if asked.path.ends_with?("payout-entries"); nil }
      shop.sync.should eq [10.minutes]
      {shop.connection.synced_until, shop.books(&.waiting_payouts).size}.should eq({nil, 0})
      SQUARE.meanwhile = nil
      shop.sync.should eq [1.hour]
      shop.books(&.waiting_payouts).size.should eq 1
    end

    it "asks with nothing locked" do
      shop = Shop.new
      shop.paid
      SQUARE.meanwhile = ->(_asked : FakeService::Asked) do
        # Whoever holds the lock would make this wait for ever.
        DATABASE.transaction do
          DATABASE.with_connection do |connection|
            connection.exec "SET LOCAL lock_timeout = '500ms'"
            connection.exec "SELECT 1 FROM organizations WHERE id = #{shop.office.org_id} FOR UPDATE"
          end
        end
        nil
      end
      item = shop.work_of("checkout").first
      OutboxJob.new(item.id).perform
      shop.work_of("service").each { |work| OutboxJob.new(work.id).perform }
      shop.invoice.due.should eq 0
      shop.connection.synced_until.should_not be_nil
      sql "UPDATE job_outbox SET done_at = NULL WHERE id = $1", item.id
    end

    it "tells the owners once when Square locks us out, and goes on after connecting again" do
      shop = Shop.new
      shop.paid
      SQUARE.tokens.clear
      shop.watch.should eq [1.hour]
      shop.sync
      {shop.connection.status, shop.work_of("mail").size}.should eq({ConnectionStatus::BROKEN, 1})
      Mailing.perform(shop.work_of("mail").first)
      Azu::Mail.deliveries.last.subject.should eq "Square needs to be connected again"
      shop.pay[0].should eq 422
      Visitor.new.send("/v1/shared-invoices/look", {token: shop.token})[1]["services"].as_a.should be_empty
      shop.connect
      shop.sync.last.should eq 1.hour
      shop.invoice.due.should eq 0
    end

    it "renews its access every week" do
      shop = Shop.new
      before = shop.connection.sealed_keys
      shop.sync
      shop.connection.sealed_keys.should eq before
      sql "UPDATE connections SET renew_at = now() - interval '1 minute' WHERE org_id = $1", shop.office.org_id
      SQUARE.failures = 1
      shop.sync.should eq [10.minutes]
      SQUARE.tokens.clear
      shop.sync.should eq [1.hour]
      shop.connection.sealed_keys.should_not eq before
      (shop.connection.renew_at.as(Time) > Time.utc + 6.days).should be_true
    end

    it "records what was paid and closes the rest before disconnecting" do
      shop = Shop.new
      shop.add_invoice("i2")
      shop.paid
      shop.pay(shop.link("i2"))
      shop.visitor.send("/v1/connections/square", method: "DELETE")[0].should eq 200
      {shop.invoice.due, SQUARE.closed?, shop.invoice("i2").due}.should eq({0, true, 3000})
      shop.watch.compact.should be_empty
      shop.sync.compact.should be_empty
    end

    it "finds what was paid while nobody could ask" do
      shop = Shop.new
      shop.pay
      SQUARE.failures = 5
      answer = shop.visitor.send("/v1/connections/square", method: "DELETE")[1]
      {answer["unfinished"], answer["revoked"]}.should eq({1, false})
      SQUARE.failures = 0
      id = SQUARE.pay
      shop.watch.compact.should be_empty
      SQUARE.pay_out([charge(id, 3000, 117)])
      shop.connect
      shop.sync
      {shop.invoice.due, shop.payout.amount, shop.movements.size, shop.problems}.should eq({0, 2883, 0, [] of String})
    end

    it "is not cut off when another company of the same seller disconnects" do
      first, second = Shop.new, Shop.new
      answer = first.visitor.send("/v1/connections/square", method: "DELETE")[1]
      {answer["revoked"], answer["shared"]}.should eq({false, true})
      second.sync.should eq [1.hour]
      answer = second.visitor.send("/v1/connections/square", method: "DELETE")[1]
      {answer["revoked"], answer["shared"]}.should eq({true, false})
    end

    it "goes on with another seller, whatever is left of the one before" do
      shop = Shop.new
      shop.paid
      shop.watch
      shop.visitor.send("/v1/connections/square", method: "DELETE")
      SQUARE.clear
      SQUARE.merchant = "M-other"
      shop.connect
      shop.sync.last.should eq 1.hour
      shop.connection.live?.should be_true
    end

    it "takes the money at one service only" do
      shop = Shop.new
      shop.visitor.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: FakePayPal::SECRET})[0].should eq 200
      PAYPAL.clear
      Visitor.new.send("/v1/shared-invoices/pay", {token: shop.token, service: "paypal"})[0].should eq 200
      shop.paid
      PAYPAL.agree
      shop.confirm["paper"]["due"].should eq 0
      shop.watch
      {PAYPAL.history.size, shop.movements.size, shop.invoice.payments.size}.should eq({0, 0, 1})
    ensure
      PAYPAL.clear
    end

    it "dates a payment today when its month is locked" do
      shop = Shop.new
      today = Dates.of(Time.utc)
      opens = ->(day : Time) { sql "UPDATE accounting_periods SET start_date = $2 WHERE org_id = $1 AND $3 BETWEEN start_date AND end_date", shop.office.org_id, day, today }
      opens.call(today - 40.days)
      shop.add_invoice("i2", on: today - 3.days)
      opens.call(today)
      shop.pay(shop.link("i2"))
      SQUARE.pay(at: today - 2.days)
      shop.watch
      shop.invoice("i2").payments.map(&.on).should eq [Dates.of(Time.utc)]
    end

    it "answers strangers nothing" do
      Shop.new
      visitor = Visitor.new
      visitor.send("/v1/shared-invoices/pay", {token: "guess", service: "square"})[0].should eq 410
      visitor.send("/v1/shared-invoices/confirm", {token: "guess"})[0].should eq 410
      visitor.send("/v1/shared-invoices/pay", {token: Shop.new.token, service: "stripe"})[0].should eq 422
    end
  end
end
