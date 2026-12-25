require "./fake_square"
require "./fake_paypal"
require "./fake_mercury"
require "./fake_plaid"
require "./fake_transfers"
require "./fake_quickbooks"
require "./fake_xero"
require "./fake_netsuite"

module Northstar::Specs
  SQUARE  = FakeSquare.new
  PAYPAL  = FakePayPal.new
  MERCURY = FakeMercury.new
  PLAID   = FakePlaid.new

  QUICKBOOKS = FakeQuickBooks.new
  XERO       = FakeXero.new
  NETSUITE   = FakeNetSuite.new
  LEDGERS    = [QUICKBOOKS, XERO, NETSUITE] of FakeLedger

  # The settings of a server that has both services, for one example.
  def self.with_services(&) : Nil
    settings = {"SQUARE_URL" => SQUARE.url, "PAYPAL_URL" => PAYPAL.url, "MERCURY_URL" => MERCURY.url, "PLAID_URL" => PLAID.url,
                "PLAID_CLIENT_ID" => FakePlaid::ID, "PLAID_SECRET" => FakePlaid::SECRET, "SQUARE_APP_ID" => FakeSquare::APP, "SQUARE_APP_SECRET" => FakeSquare::SECRET,
                "QUICKBOOKS_URL" => QUICKBOOKS.url, "QUICKBOOKS_APP_ID" => "qb-spec", "QUICKBOOKS_APP_SECRET" => FakeLedger::SECRET,
                "XERO_URL" => XERO.url, "XERO_APP_ID" => "xero-spec", "XERO_APP_SECRET" => FakeLedger::SECRET, "NETSUITE_URL" => NETSUITE.url}
    settings.each { |name, value| ENV[name] = value }
    # Every example has a seller of its own.
    SQUARE.merchant = "M-#{Random::Secure.hex(4)}"
    MERCURY.begin
    PLAID.begin
    LEDGERS.each(&.begin)
    yield
  ensure
    settings.try(&.each_key { |name| ENV.delete(name) })
  end

  # A server whose one company with Plaid Transfer is this one.
  def self.paying_through_plaid(org_id : Int64, &) : Nil
    settings = {"PLAID_TRANSFER_COMPANY" => org_id.to_s, "PLAID_URL" => PLAID.url, "PLAID_CLIENT_ID" => FakePlaid::ID, "PLAID_SECRET" => FakePlaid::SECRET}
    before = settings.keys.to_h { |name| {name, ENV[name]?} }
    settings.each { |name, value| ENV[name] = value }
    yield
  ensure
    before.try(&.each { |name, value| ENV[name] = value })
  end

  # Every row of a company in every table, and all of the few tables that belong to none.
  def self.everything_about(org_id : Int64) : String
    tables = DATABASE.with_connection(&.query_all(<<-SQL, as: {String, Bool}))
      SELECT tablename::text, EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = tablename AND column_name = 'org_id')
      FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'organizations'
      SQL
    tables.join do |table, has_company|
      mine = "WHERE org_id = #{org_id}" if has_company
      DATABASE.with_connection(&.query_one(%(SELECT COALESCE(string_agg(t::text, ' '), '') FROM "#{table}" t #{mine}), as: String))
    end
  end
end
