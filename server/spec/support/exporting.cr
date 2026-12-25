require "./billing"
require "./services"

module Northstar::Specs
  # An office with accounting software to connect, and what its worker does.
  class Exporting < Billing
    getter ledger : FakeLedger
    getter today : Day = Dates.of(Azu::Clock.now)

    def initialize(@ledger : FakeLedger)
      super()
    end

    def month(back : Int32 = 0) : Day
      today.at_beginning_of_month.shift(months: -back)
    end

    # Goes through whatever this service asks for. `realm` is another company than the one here.
    def sign_in(visitor : Visitor = @visitor, realm : String = ledger.company) : {Int32, JSON::Any}
      return certify if ledger.is_a?(FakeNetSuite)
      _, begun = visitor.send("/v1/connections/#{ledger.service}/begin")
      state = URI::Params.parse(URI.parse(begun["address"].as_s).query.to_s)["state"]
      visitor.send("/v1/connections/finish", {state: state, code: ledger.allow, realmId: realm})
    end

    def certify(address : String = NETSUITE.address, client = FakeNetSuite::CLIENT_ID) : {Int32, JSON::Any}
      status, made = @visitor.send("/v1/connections/netsuite/certificate")
      status.should eq 200
      NETSUITE.certificate = made["certificate"].as_s
      @visitor.send("/v1/connections/netsuite", {address: address, clientId: client, certificateId: FakeNetSuite::CERTIFICATE_ID})
    end

    # Connected, with every account matched to one Northstar made there.
    def connect : self
      sign_in[0].should eq 200
      @visitor.send("/v1/export/accounts/refresh")[0].should eq 200
      @visitor.send("/v1/export/accounts/create", {accounts: Chart::SYSTEM.map(&.code)})[0].should eq 200 unless ledger.is_a?(FakeNetSuite)
      match(state["accounts"].as_a.reject(&.["outsideId"]?).to_h { |row| {row["account"].as_s, row["suggestedId"].as_s} })[0].should eq 200 if ledger.is_a?(FakeNetSuite)
      self
    end

    def match(accounts : Hash(String, String?), revision = state["revision"]) : {Int32, JSON::Any}
      @visitor.command("/v1/export/accounts", {matches: accounts.map { |account, id| {account: account, outsideId: id} }, revision: revision})
    end

    def start(from : Day = month, opening = false) : {Int32, JSON::Any}
      @visitor.command("/v1/export/start", {from: Dates::WIRE.format(from), opening: opening, revision: state["revision"]})
    end

    def try_again(entry : String? = nil, visitor : Visitor = @visitor) : {Int32, JSON::Any}
      visitor.command("/v1/export/retry", {entryId: entry})
    end

    def state : JSON::Any
      status, state = @visitor.get("/v1/export")
      status.should eq 200
      state
    end

    # What the worker does next. The answers are how long it waits.
    def work : Array(Time::Span?)
      work_of("export").map { |item| EntryExport.perform(item).tap { |again| Outbox.close(item.id) unless again } }
    end

    def connection : Connection
      books(&.connection(ledger.service)).as(Connection)
    end

    def export : Export
      books(&.export_of(connection)).as(Export)
    end

    def row(entry_id : String) : ExportedEntry
      books(&.exported_entry(export, entry_id)).as(ExportedEntry)
    end

    # As if so much time had passed since the last question about an entry.
    def later(minutes : Int32) : Nil
      Specs.sql("UPDATE exported_entries SET asked_at = asked_at - make_interval(mins => $2) WHERE org_id = $1 AND status = 'SENDING'", @office.org_id, minutes)
    end

    # What went through each of our accounts, under the name Northstar gave it there.
    def ours(from : Day = month) : Hash(String, Int64)
      DATABASE.with_connection(&.query_all(<<-SQL, @office.org_id, from, as: {String, Int64})).to_h { |account, sum| {"#{Chart.new(Chart::SYSTEM).name(account)} (Northstar)", sum} }
        SELECT account, sum(debit_cents - credit_cents)::bigint FROM journal_lines WHERE org_id = $1 AND posting_date >= $2
        GROUP BY account HAVING sum(debit_cents - credit_cents) <> 0
        SQL
    end

    def pay(id : String = "i1", cents : Int64 = 1000_i64) : Nil
      invoice = invoice(id)
      @visitor.command("/v1/invoices/#{id}/payments", {amount: cents, on: Dates::WIRE.format(today), revision: invoice.revision})[0].should eq 200
    end

    def reverse(entry_id : String) : String
      status, answer = @visitor.command("/v1/entries/#{entry_id}/reverse")
      status.should eq 200
      answer.to_json
      books(&.reversal_of(entry_id)).as(JournalEntry).id
    end
  end
end
