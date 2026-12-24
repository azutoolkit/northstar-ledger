require "./fake_square"
require "./fake_paypal"
require "./fake_mercury"

module Northstar::Specs
  SQUARE  = FakeSquare.new
  PAYPAL  = FakePayPal.new
  MERCURY = FakeMercury.new

  # The settings of a server that has both services, for one example.
  def self.with_services(&) : Nil
    settings = {"SQUARE_URL" => SQUARE.url, "PAYPAL_URL" => PAYPAL.url, "MERCURY_URL" => MERCURY.url, "SQUARE_APP_ID" => FakeSquare::APP, "SQUARE_APP_SECRET" => FakeSquare::SECRET}
    settings.each { |name, value| ENV[name] = value }
    # Every example has a seller of its own.
    SQUARE.merchant = "M-#{Random::Secure.hex(4)}"
    MERCURY.begin
    yield
  ensure
    settings.try(&.each_key { |name| ENV.delete(name) })
  end
end
