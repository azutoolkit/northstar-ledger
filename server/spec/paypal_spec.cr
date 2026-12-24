require "./spec_helper"
require "./support/shop"

# What is different at PayPal: money moves only when it is collected, and there are no payouts, only a balance.
module Northstar::Specs
  private def self.money(shop : Shop) : Array({MovementKind, Int64, Int64})
    shop.movements.map { |one| {one.kind, one.amount, one.fee} }
  end

  private def self.payouts(shop : Shop) : Array({Int64, Int64})
    shop.books(&.waiting_payouts).map { |one| {one.amount, one.left} }
  end

  # Before anything that happens now, and long enough ago to be listed.
  private def self.ago(hours : Int32) : Time
    Time.utc - hours.hours
  end

  # The company connected PayPal a while ago, and paid an invoice right then. Answers what PayPal calls the payment.
  private def self.settled(shop : Shop) : String
    order = shop.paid
    shop.confirm["paper"]["due"].should eq 0
    sql "UPDATE connections SET began_at = now() - interval '20 days' WHERE org_id = $1", shop.office.org_id
    row = PAYPAL.history.pop["transaction_info"]
    PAYPAL.balance = 0
    PAYPAL.happen("T0006", 3000, 95, id: row["transaction_id"].as_s, at: ago(72))
    PAYPAL.captured(order)["id"].as_s
  end

  describe "Paying an invoice with PayPal" do
    around_each do |example|
      PAYPAL.clear
      with_services { example.run }
      PAYPAL.failures, PAYPAL.meanwhile = 0, nil
    end

    it "collects what a customer agreed to, once, with its fee" do
      shop = Shop.new("paypal")
      status, answer = shop.pay
      {status, answer["address"].as_s.starts_with?("https://www.paypal.com/")}.should eq({200, true})
      asked = PAYPAL.asked_for("/v2/checkout/orders").first.json
      asked["purchase_units"][0]["amount"].should eq({"currency_code" => "USD", "value" => "30.00"})
      page = asked["payment_source"]["paypal"]["experience_context"]
      {page["return_url"].as_s.ends_with?("/i?paid=paypal"), page["cancel_url"].as_s.ends_with?("/i"), page["shipping_preference"]}.should eq({true, true, "NO_SHIPPING"})
      shop.watch.should eq [10.seconds]
      PAYPAL.agree
      finished = Channel(Nil).new
      3.times { spawn { shop.confirm; finished.send(nil) } }
      2.times { spawn { shop.watch; finished.send(nil) } }
      5.times { finished.receive }
      shop.invoice.payments.map { |one| {one.amount, one.service, one.fee} }.should eq [{3000, "paypal", 95}]
      {PAYPAL.history.size, shop.balance("1030"), shop.problems}.should eq({1, 3000, [] of String})
    end

    it "does not collect what is no longer owed" do
      shop = Shop.new("paypal")
      shop.paid
      shop.visitor.command("/v1/invoices/i1/void", {revision: 1})[0].should eq 200
      shop.confirm
      shop.watch.compact.should be_empty
      {PAYPAL.history.size, shop.movements.size}.should eq({0, 0})
    end

    it "lets a customer try again after their card was declined" do
      shop = Shop.new("paypal")
      shop.paid
      PAYPAL.outcome = "DECLINED"
      shop.confirm["services"].should eq ["paypal"]
      PAYPAL.outcome = "COMPLETED"
      shop.pay[0].should eq 200
      PAYPAL.orders.size.should eq 1
      PAYPAL.agree
      shop.confirm["paper"]["due"].should eq 0
    end

    it "waits for money that is held for days, and still finds its place in a withdrawal" do
      shop = Shop.new("paypal")
      order = shop.paid
      PAYPAL.outcome = "PENDING"
      shop.confirm["confirming"].should be_true
      shop.pay[0].should eq 422
      sql "UPDATE checkouts SET started_at = now() - interval '4 days' WHERE org_id = $1", shop.office.org_id
      shop.watch.should eq [1.hour]
      shop.confirm["confirming"].should be_true
      sql "UPDATE connections SET began_at = now() - interval '20 days' WHERE org_id = $1", shop.office.org_id
      PAYPAL.happen("T0006", 1000, 40, at: ago(120))
      PAYPAL.happen("T0400", -900, id: "W1", at: ago(90))
      shop.sync
      payouts(shop).should eq [{900, 60}]
      # It is listed under the day it was begun.
      PAYPAL.settle(order, "COMPLETED", 95)
      late = PAYPAL.history.pop["transaction_info"]
      PAYPAL.balance -= 2905
      PAYPAL.happen("T0006", 3000, 95, id: late["transaction_id"].as_s, at: ago(96))
      shop.watch.compact.should be_empty
      PAYPAL.happen("T0400", -2965, id: "W2", at: ago(5))
      shop.sync
      {shop.invoice.due, payouts(shop), money(shop)}.should eq({0, [{900, 60}, {2965, 0}], [{MovementKind::OTHER, 1000, 40}]})
      shop.problems.should be_empty
    end

    it "reads withdrawals from the balance, and carries over what stays" do
      shop = Shop.new("paypal")
      PAYPAL.page = 2
      id = settled(shop)
      PAYPAL.history.unshift(PAYPAL.history.pop)
      PAYPAL.happen("T0006", 5000, 160, at: ago(71))
      PAYPAL.happen("T0006", 9900, 0, at: ago(70), currency: "EUR")
      PAYPAL.happen("T1503", -500, at: ago(69), status: "S").tap { PAYPAL.balance += 500 }
      PAYPAL.happen("T0400", -4000, id: "W1", at: ago(60))
      PAYPAL.happen("T1107", -1000, -10, about: id, at: ago(50))
      PAYPAL.happen("T0106", -2000, at: ago(49))
      PAYPAL.happen("T1201", -400, about: "somebody else's", at: ago(48))
      PAYPAL.happen("T0400", -300, id: "W2", at: ago(10))
      # Too young: something before it may still be missing.
      PAYPAL.happen("T0400", -20, id: "W3", at: ago(2))
      2.times { shop.sync }
      payouts(shop).should eq [{4000, 3745}, {300, 55}]
      money(shop).should eq [
        {MovementKind::REFUND, -1000, -10}, {MovementKind::OTHER, 5000, 160}, {MovementKind::FEE, 0, 2000}, {MovementKind::OTHER, -400, 0},
      ]
      shop.problems.should be_empty
    end

    it "leaves what lay there before it was connected to a person" do
      shop = Shop.new("paypal")
      settled(shop)
      sql "UPDATE connections SET began_at = now() - interval '4 days' WHERE org_id = $1", shop.office.org_id
      PAYPAL.balance += 70000
      PAYPAL.happen("T0400", -10000, id: "W1", at: ago(24))
      shop.sync
      {payouts(shop), money(shop)}.should eq({[{10000, 62905}], [{MovementKind::OTHER, 70000, 0}]})
      shop.problems.should be_empty
    end

    it "puts back what the bank did not take" do
      shop = Shop.new("paypal")
      settled(shop)
      PAYPAL.happen("T0400", -2000, id: "W1", at: ago(60))
      shop.sync
      PAYPAL.happen("T0006", 1000, 40, at: ago(50))
      PAYPAL.happen("T0400", -1500, id: "W2", at: ago(40))
      shop.sync
      payouts(shop).should eq [{2000, 905}, {1500, 365}]
      # The first one comes back after the second went out.
      PAYPAL.happen("T1101", 2000, about: "W1", at: ago(30))
      PAYPAL.happen("T0400", -2365, id: "W3", at: ago(20))
      2.times { shop.sync }
      payouts(shop).should eq [{1500, 2365}, {2365, 0}]
      shop.problems.should be_empty

      # This one comes back before anything follows it.
      PAYPAL.happen("T1101", 2365, about: "W3", at: ago(19))
      shop.sync
      PAYPAL.happen("T0400", -2365, id: "W4", at: ago(18))
      # And one that Northstar never saw before it came back.
      PAYPAL.happen("T0006", 800, 30, at: ago(17))
      PAYPAL.happen("T0400", -770, id: "W5", at: ago(16))
      PAYPAL.happen("T1101", 770, about: "W5", at: ago(15))
      PAYPAL.happen("T0400", -700, id: "W6", at: ago(14))
      2.times { shop.sync }
      payouts(shop).should eq [{1500, 2365}, {2365, 0}, {700, 70}]
      shop.problems.should be_empty
    end

    it "corrects every withdrawal after one that came back" do
      shop = Shop.new("paypal")
      settled(shop)
      PAYPAL.happen("T0400", -2000, id: "W1", at: ago(60))
      PAYPAL.happen("T0006", 1000, 40, at: ago(50))
      PAYPAL.happen("T0400", -1865, id: "W2", at: ago(40))
      PAYPAL.happen("T0006", 700, 0, at: ago(35))
      PAYPAL.happen("T0400", -300, id: "W3", at: ago(30))
      shop.sync
      payouts(shop).should eq [{2000, 905}, {1865, 0}, {300, 400}]
      PAYPAL.happen("T1101", 2000, about: "W1", at: ago(20))
      shop.sync
      payouts(shop).should eq [{1865, 2000}, {300, 2400}]
      PAYPAL.happen("T0400", -2400, id: "W4", at: ago(10))
      2.times { shop.sync }
      payouts(shop).should eq [{1865, 2000}, {300, 2400}, {2400, 0}]
      shop.problems.should be_empty
    end

    it "waits for a withdrawal that is not certain, and reads none after it" do
      shop = Shop.new("paypal")
      settled(shop)
      PAYPAL.happen("T0400", -2000, id: "W1", at: ago(60), status: "P")
      PAYPAL.happen("T0006", 1000, 40, at: ago(50))
      PAYPAL.happen("T0400", -1500, id: "W2", at: ago(40))
      shop.sync
      payouts(shop).should be_empty
      row = PAYPAL.history.index! { |one| one["transaction_info"]["transaction_id"] == "W1" }
      PAYPAL.history[row]["transaction_info"].as_h["transaction_status"] = JSON::Any.new("S")
      shop.sync
      {payouts(shop), money(shop)}.should eq({[{2000, 905}, {1500, 365}], [{MovementKind::OTHER, 1000, 40}]})
    end

    it "asks a person about money it cannot have missed" do
      shop = Shop.new("paypal")
      settled(shop)
      PAYPAL.happen("T0400", -2905, id: "W1", at: ago(60))
      shop.sync
      # Begun before the withdrawal and certain only after it.
      PAYPAL.happen("T0006", 1000, 40, at: ago(70))
      PAYPAL.happen("T0400", -960, id: "W2", at: ago(20))
      shop.sync
      {payouts(shop), money(shop)}.should eq({[{2905, 0}, {960, 0}], [{MovementKind::OTHER, 960, 0}]})
      shop.problems.should be_empty
    end

    it "keeps the balances of two accounts apart" do
      shop = Shop.new("paypal")
      settled(shop)
      PAYPAL.happen("T0400", -2000, id: "W1", at: ago(60))
      shop.sync
      shop.visitor.send("/v1/connections/paypal", method: "DELETE")[0].should eq 200
      PAYPAL.clear
      first, PAYPAL.account = PAYPAL.account, "PPSECOND"
      shop.connect
      sql "UPDATE connections SET began_at = now() - interval '3 days' WHERE org_id = $1", shop.office.org_id
      PAYPAL.balance = 1000
      PAYPAL.happen("T0400", -1000, id: "X1", at: ago(20))
      shop.sync
      {payouts(shop), money(shop)}.should eq({[{2000, 905}, {1000, 0}], [{MovementKind::OTHER, 1000, 0}]})
      # Back at the first one, everything since is read.
      shop.visitor.send("/v1/connections/paypal", method: "DELETE")
      PAYPAL.clear
      PAYPAL.account = first
      shop.connect
      PAYPAL.happen("T0400", -905, id: "W2", at: ago(10))
      shop.sync
      {payouts(shop).last, shop.problems}.should eq({ {905, 0}, [] of String })
    ensure
      PAYPAL.account = first if first
    end

    it "reads further back than PayPal lists at once" do
      shop = Shop.new("paypal")
      settled(shop)
      sql "UPDATE connections SET began_at = now() - interval '100 days' WHERE org_id = $1", shop.office.org_id
      PAYPAL.happen("T0006", 1000, 0, at: Time.utc - 95.days)
      PAYPAL.happen("T0400", -3905, id: "W1", at: ago(24))
      shop.sync
      payouts(shop).should eq [{3905, 0}]
      shop.problems.should be_empty
    end
  end
end
