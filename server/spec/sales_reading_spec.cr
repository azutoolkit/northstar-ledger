require "./spec_helper"
require "./support/contracts"

# What becomes of an answer about a contract or an invoice, without a file or a database.
module Northstar::Specs::SalesReading
  alias C = Contracts

  private def self.amounts(facts : SalesFacts) : Array(Int64)
    facts.payments.map(&.amount)
  end

  private def self.dates(facts : SalesFacts) : Array(String)
    facts.payments.map { |payment| payment.issue_date.try { |day| Dates::WIRE.format(day) } || "none" }
  end

  private def self.fee(**changes)
    {every: "month", label: "Coffee service", amount: "500.00", start: "2026-06-15", end: ""}.merge(changes)
  end

  private def self.only(fee) : String
    C.answer(payments: [] of String, subtotal: "", recurring: fee)
  end

  describe "Reading a contract" do
    it "lists each payment with its day, its share and how long there is to pay" do
      facts = C.facts(C.answer)
      amounts(facts).should eq [400_000, 400_000, 200_000]
      dates(facts).should eq %w[2026-12-20 2027-02-01 2027-03-01]
      facts.payments.first.due_date.should eq Time.utc(2027, 1, 4)
      facts.payments.first.items.should eq [InvoiceItem.new(description: "Setup, 40% on signing", quantity: 1, unit_price: 400_000_i64)]
      facts.buyer.should eq SalesBuyer.new(name: "Harbor Books LLC", email: "accounts@harbor.example", address: "12 Pier Road\nPortland, ME 04101")
      facts.concerns.should be_empty
    end

    it "gives the last payment what rounding left over" do
      thirds = ->(text : String) { Array.new(3) { C.payment(percent: text, invoice_date: "2027-01-01") } }
      amounts(C.facts(C.answer(subtotal: "100.00", payments: thirds.call("33.3")))).should eq [3330, 3330, 3340]
      amounts(C.facts(C.answer(subtotal: "100.00", payments: thirds.call("33.3333")))).should eq [3333, 3333, 3334]
      amounts(C.facts(C.answer(subtotal: "0.05", payments: Array.new(2) { C.payment(percent: "50", invoice_date: "2027-01-01") }))).should eq [3, 2]
      mixed = [C.payment(amount: "33.35", invoice_date: "2027-01-01"), C.payment(percent: "66.6", invoice_date: "2027-02-01")]
      amounts(C.facts(C.answer(subtotal: "100.00", payments: mixed))).should eq [3335, 6665]
    end

    it "makes nothing up when the shares are not everything" do
      facts = C.facts(C.answer(payments: Array.new(3) { C.payment(percent: "20", invoice_date: "2027-01-01") }))
      amounts(facts).should eq [200_000, 200_000, 200_000]
      facts.concerns.should eq ["The payments come to 6,000.00, and the file says 10,000.00 before tax."]
    end

    it "says when the shares are nearly everything, and refuses those of nothing" do
      facts = C.facts(C.answer(payments: %w[40 30 29].map { |text| C.payment(percent: text, invoice_date: "2027-01-01") }))
      amounts(facts).should eq [400_000, 300_000, 300_000]
      facts.concerns.should eq ["The shares in the file do not quite come to everything. The last payment takes the rest."]
      C.refusal(C.answer(subtotal: "", total: "50.00", tax: "80.00")).should contain "the price could not be read"
    end

    it "takes shares of the price before tax" do
      facts = C.facts(C.answer(subtotal: "", total: "108.00", tax: "8.00", payments: [C.payment(percent: "100", invoice_date: "2027-01-01")]))
      amounts(facts).should eq [10_000]
    end

    it "bills an agreement without a schedule in one payment" do
      facts = C.facts(C.answer(payments: [C.payment(label: "Setup")]))
      amounts(facts).should eq [1_000_000]
      facts.concerns.should eq ["The file has no date. The draft gets today's."]
    end

    it "dates an invoice as long before the last day to pay as the buyer is given" do
      payment = [C.payment(amount: "10000", due_date: "2027-02-01")]
      dates(C.facts(C.answer(payments: payment))).should eq ["2027-01-17"]
      facts = C.facts(C.answer(payments: payment, days_to_pay: ""))
      dates(facts).should eq ["2027-02-01"]
      facts.payments.first.due_date.should eq Time.utc(2027, 2, 1)
    end

    it "says when dates are missing, and never takes one that does not exist" do
      payments = ["2027-02-30", "soon", "0001-01-01", "2027-02-01"].map { |day| C.payment(amount: "2500", invoice_date: day) }
      facts = C.facts(C.answer(payments: payments))
      dates(facts).should eq %w[none none none 2027-02-01]
      facts.concerns.should eq ["3 of 4 payments have no date. Their drafts get today's."]
    end
  end

  describe "Reading a fee that repeats" do
    it "lists this period and the eleven after it when it has no end" do
      facts = C.facts(only(fee))
      facts.payments.size.should eq 12
      dates(facts).values_at(0, 1, 11).should eq({"2026-12-15", "2027-01-15", "2027-11-15"})
      amounts(facts).uniq.should eq [50_000]
      dates(C.facts(only(fee(start: "2027-03-31")))).first(3).should eq %w[2027-03-31 2027-04-30 2027-05-31]
      dates(C.facts(only(fee(every: "year", start: "2020-01-01")))).values_at(0, 11).should eq({"2026-01-01", "2037-01-01"})
      dates(C.facts(only(fee(every: "week", start: "2026-12-24")))).values_at(0, 11).should eq({"2026-12-24", "2027-03-11"})
    end

    it "lists all of it when it has one" do
      dates(C.facts(only(fee(start: "2027-01-01", end: "2027-12-31")))).size.should eq 12
      dates(C.facts(only(fee(start: "2027-01-01", end: "2028-01-01")))).size.should eq 12
      dates(C.facts(only(fee(every: "quarter", start: "2027-01-01", end: "2027-12-31")))).should eq %w[2027-01-01 2027-04-01 2027-07-01 2027-10-01]
    end

    it "leaves out what is long over, and stops at sixty" do
      facts = C.facts(only(fee(start: "2015-01-01", end: "2027-03-31")))
      dates(facts).should eq %w[2026-12-01 2027-01-01 2027-02-01 2027-03-01]
      facts.concerns.should eq ["“Coffee service” began earlier. Only this period and the ones after it are listed."]
      facts = C.facts(only(fee(start: "2027-01-01", end: "2040-12-31")))
      facts.payments.size.should eq 60
      facts.concerns.should eq ["The file has 168 payments. Only the first 60 are listed."]
    end

    it "begins today when the file does not say when" do
      facts = C.facts(only(fee(start: "")))
      dates(facts).first.should eq "2026-12-24"
      facts.concerns.first.should eq "The file does not say when “Coffee service” begins, so it is listed from today."
    end

    it "says what a person may miss among the payments" do
      said = ->(changes : String) { C.facts(changes).concerns }
      said.call(only(fee(start: "2027-01-01"))).should eq ["“Coffee service” has no end in the file. 12 payments are listed, and later ones need an invoice of their own."]
      said.call(only(fee(start: "2025-01-01"))).first.should eq "“Coffee service” began earlier. Only this period and the ones after it are listed."
      said.call(only(fee(start: "2027-01-01", end: "2027-12-01"))).should eq ["“Coffee service” ends on December 1, 2027, the day another period would begin. That one is not listed."]
      said.call(only(fee(start: "2027-01-01", end: "2027-12-31"))).should be_empty
      said.call(only(fee(start: "2027-01-01", end: "2026-01-01"))).should eq ["The file has “Coffee service” end before it begins. Only its first payment is listed."]
    end

    it "says on each invoice which period it is for" do
      C.facts(only(fee)).payments.first.items.first.description.should eq "Coffee service, from December 15, 2026"
      C.facts(only(fee(label: "f" * 200))).payments.first.items.first.description.size.should eq 120
    end

    it "keeps the other payments when it does not say what it costs" do
      facts = C.facts(C.answer(subtotal: "", payments: [C.payment(amount: "100", invoice_date: "2027-01-01")], recurring: fee(amount: "")))
      amounts(facts).should eq [10_000]
      facts.concerns.should eq ["The file does not say what “Coffee service” comes to, so it is not listed."]
    end
  end

  describe "Reading an invoice" do
    it "keeps its items, dates and number" do
      facts = C.facts(C.invoice)
      facts.payments.first.items.should eq [InvoiceItem.new(description: "House blend", quantity: 10, unit_price: 1500_i64)]
      {facts.number, dates(facts), facts.payments.first.due_date, facts.taxed}.should eq({"2026-114", ["2026-12-10"], Time.utc(2027, 1, 9), false})
      facts.concerns.should be_empty
    end

    it "makes one item of a part quantity, and of a price that does not come to the amount" do
      items = [C.item("Consulting", "1.5", "100.00", "150.00"), C.item("Beans", "3", "3.33", "10.00"), C.item("Trays", "2", "5.00", "")]
      facts = C.facts(C.invoice(subtotal: "170.00", total: "170.00", payments: [C.payment(label: "Work", invoice_date: "2026-12-10", items: items)]))
      facts.payments.first.items.map { |one| {one.description, one.quantity, one.unit_price} }.should eq [{"Consulting (1.5)", 1, 15_000}, {"Beans (3)", 1, 1000}, {"Trays", 2, 500}]
      facts.concerns.should be_empty
    end

    it "takes prices with parts of a cent, and large or part quantities without an amount" do
      items = [C.item("Labels", "1000", "0.045", "45.00"), C.item("Consulting", "1.5", "100.00", ""), C.item("Stickers", "12000", "0.0125", "")]
      facts = C.facts(C.invoice(subtotal: "345.00", total: "345.00", payments: [C.payment(invoice_date: "2026-12-10", items: items)]))
      facts.payments.first.items.map { |one| {one.description, one.quantity, one.unit_price} }.should eq [{"Labels (1000)", 1, 4500}, {"Consulting (1.5)", 1, 15_000}, {"Stickers (12000)", 1, 15_000}]
      facts.concerns.should be_empty
      unclear = [C.payment(label: "Work", amount: "150.00", invoice_date: "2026-12-10", items: [C.item("Work", "some", "", "")])]
      C.facts(C.invoice(payments: unclear)).payments.first.items.should eq [InvoiceItem.new(description: "Work", quantity: 1, unit_price: 15_000_i64)]
    end

    it "names a payment it cannot list" do
      payments = [C.payment(label: "Start", amount: "100.00", invoice_date: "2027-01-01"), C.payment(label: "Final, on completion")]
      facts = C.facts(C.answer(subtotal: "", payments: payments))
      amounts(facts).should eq [10_000]
      facts.concerns.should eq ["The file does not say what “Final, on completion” comes to, so it is not listed."]
    end

    it "says that a discount may not be taken off the whole price" do
      payment = C.facts(C.answer(subtotal: "1000.00", payments: [C.payment(discount: "100.00", invoice_date: "2027-01-01")])).payments.first
      {payment.amount, payment.note}.should eq({100_000, "The file takes off 100.00. Check whether this amount is what is left."})
      C.facts(C.answer(subtotal: "", payments: [C.payment(amount: "900.00", discount: "100.00", invoice_date: "2027-01-01")])).payments.first.note.should be_nil
    end

    it "compares tax without a rate with the price it is on" do
      policy = Books.view(Company.new.org_id, &.policy).copy_with(sales_tax_bps: 825)
      items = [C.item("House blend", "10", "15.00", "150.00")]
      of = ->(changes : String) { SalesDocuments::Tax.of(C.facts(changes), policy).note }
      of.call(C.invoice(subtotal: "125.00", tax: "10.31", total: "135.31", payments: [C.payment(discount: "25.00", items: items)])).should be_nil
      of.call(C.invoice(tax: "7.50", total: "157.50")).should eq "The file charges 7.50 of sales tax, which is another rate. Here it is 8.25%."
      of.call(C.invoice(subtotal: "", tax: "7.50", total: "")).should eq "The file charges 7.50 of sales tax. Here it is 8.25%."
    end

    it "says what a discount takes off, and puts nothing below zero on it" do
      [{"25.00", "0"}, {"", "-25.00"}].each do |discount, line|
        items = [C.item("House blend", "10", "15.00", "150.00"), C.item("Thank you", "1", line, line)]
        facts = C.facts(C.invoice(subtotal: "125.00", total: "125.00", payments: [C.payment(invoice_date: "2026-12-10", discount: discount, items: items)]))
        payment = facts.payments.first
        payment.items.size.should eq 1
        payment.note.should eq "The file takes off 25.00, and these items do not. Lower a price to give the discount."
        facts.concerns.should be_empty
      end
    end

    it "makes one item of more than fifty" do
      items = Array.new(51) { C.item("Bag", "1", "1.00", "1.00") }
      payment = C.facts(C.invoice(subtotal: "51.00", total: "51.00", payments: [C.payment(label: "Bags", items: items)])).payments.first
      payment.items.should eq [InvoiceItem.new(description: "Bags", quantity: 1, unit_price: 5100_i64)]
      payment.note.to_s.should contain "The file has 51 items"
    end

    it "says when it does not add up" do
      C.facts(C.invoice(subtotal: "160.00", total: "160.00")).concerns.should eq ["The payments come to 150.00, and the file says 160.00 before tax."]
      C.facts(C.invoice(tax: "12.00", total: "170.00")).concerns.first.should contain "150.00 and 12.00 of tax are not 170.00"
      wrong = [C.payment(label: "Beans", invoice_date: "2026-12-10", amount: "140.00", items: [C.item("House blend", "10", "15.00", "150.00")])]
      C.facts(C.invoice(subtotal: "140.00", total: "140.00", payments: wrong)).concerns.should eq ["The items of “Beans” come to 150.00, and the file says 140.00."]
    end

    it "reads the rate of the tax" do
      {"8.25" => 825, "7" => 700, "7%" => 700, "0" => nil, "" => nil, "a lot" => nil}.each do |text, bps|
        C.facts(C.invoice(tax_rate: text)).tax_bps.should eq bps
      end
      C.facts(C.invoice(tax: "12.00", total: "162.00")).taxed.should be_true
    end
  end

  describe "A file that cannot be billed" do
    it "says why" do
      C.refusal(C.answer(kind: "other")).should eq "This does not look like a contract, a quote, an order or an invoice."
      C.refusal(C.answer(currency: "EUR")).should eq "This file is in EUR. Only US dollars can be billed."
      C.refusal(C.answer(currency: "")).should contain "does not say its currency"
      C.refusal(C.answer(payments: [] of String)).should eq "There is nothing to bill in this file."
      C.refusal(C.answer(payments: [C.payment(amount: "0")])).should eq "There is nothing to bill in this file."
      ["a lot", "1,000", "١٢٣", "1e9", "99999999999"].each do |amount|
        C.refusal(C.answer(payments: [C.payment(amount: amount)])).should eq "An amount in this file could not be read."
      end
      C.refusal(C.answer(subtotal: "")).should contain "gives shares of a price"
      C.refusal(C.answer(payments: [C.payment(percent: "140")])).should eq "An amount in this file could not be read."
    end

    it "is one the company was sent, however its name is written" do
      sent = C.facts(C.invoice(seller: "Harbor Books", buyer: "FERNHILL COFFEE, INC."))
      SalesDocuments::Answer.for_buyer?(sent, "Fernhill Coffee").should be_true
      SalesDocuments::Answer.for_buyer?(C.facts(C.invoice), "Fernhill Coffee").should be_false
      # Between two parts of one company, it is the seller's too.
      SalesDocuments::Answer.for_buyer?(C.facts(C.invoice(buyer: "Fernhill Coffee LLC")), "Fernhill Coffee").should be_false
    end

    it "is kept to plain text of a bearable length" do
      facts = C.facts(C.invoice(summary: "a\u0000b\u202e#{"x" * 999}", payments: [C.payment(label: "L" * 500, items: [C.item("d" * 500, "1.5", "", "150.00")])]))
      facts.summary.size.should eq 300
      facts.summary.should start_with "a b x"
      facts.payments.first.items.first.description.size.should eq 120
      facts.payments.first.items.first.description.should end_with "d (1.5)"
    end
  end
end
