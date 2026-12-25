require "./fake_claude"

module Northstar::Specs
  # Contracts and invoices as files, for a reader on a local port that answers what the file holds.
  module Contracts
    extend self

    READER = FakeClaude.new

    def reader : SalesDocuments::Reader
      SalesDocuments::Reader.new(Documents::Claude.new("spec-only", "spec-model", URI.parse(READER.url)))
    end

    NOTHING = {every: "none", label: "", amount: "", start: "", end: ""}

    # A website for a new customer of the sample company, in three payments.
    def answer(**changes) : String
      {
        kind: "contract", seller: "Fernhill Coffee", buyer: "Harbor Books LLC", buyer_email: "Accounts@Harbor.example",
        buyer_address: "12 Pier Road\nPortland, ME 04101", number: "C-77", currency: "USD", subtotal: "10000.00", tax: "", tax_rate: "", total: "",
        days_to_pay: "15", recurring: NOTHING, summary: "Coffee service set up for Harbor Books in three payments.",
        payments: [
          payment(label: "Setup, 40% on signing", percent: "40", invoice_date: "2026-12-20"),
          payment(label: "Setup, 40% on delivery", percent: "40", invoice_date: "2027-02-01"),
          payment(label: "Setup, 20% after a month", percent: "20", invoice_date: "2027-03-01"),
        ],
      }.merge(changes).to_json
    end

    def payment(**changes)
      {label: "Setup", invoice_date: "", due_date: "", amount: "", percent: "", discount: "", items: [] of NamedTuple(description: String, quantity: String, unit_price: String, amount: String)}.merge(changes)
    end

    def item(description : String, quantity : String, unit_price : String, amount : String)
      {description: description, quantity: quantity, unit_price: unit_price, amount: amount}
    end

    # An invoice from another tool.
    def invoice(**changes) : String
      answer(**{
        kind: "invoice", number: "2026-114", subtotal: "150.00", total: "150.00",
        payments: [payment(label: "Beans", invoice_date: "2026-12-10", due_date: "2027-01-09", items: [item("House blend", "10", "15.00", "150.00")])],
      }.merge(changes))
    end

    def facts(answer : String, today : String = "2026-12-24") : SalesFacts
      parsed = Azu::Structured.parse(SalesDocuments::Reader::Reading, answer).value || raise "The answer does not fit"
      SalesDocuments::Answer.new(parsed, Dates::WIRE.parse(today)).facts
    end

    def refusal(answer : String) : String
      facts(answer)
      "It was read"
    rescue ex : Documents::BillReader::Unusable
      ex.message.to_s
    end
  end
end
