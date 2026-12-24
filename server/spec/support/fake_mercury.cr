require "./fake_service"

module Northstar::Specs
  # Stands in for Mercury. It lists what began in the days asked for, page by page.
  class FakeMercury < FakeService
    TOKEN = "secret-token:mercury_production_wma_spec"

    property company = "org-1"
    property accounts = [] of {id: String, name: String, kind: String, status: String}
    property balance = 0.0
    getter transactions = [] of Hash(String, JSON::Any)
    # The most it lists at once, whatever is asked for.
    property page = 1_000

    def begin : Nil
      @company, @balance = "org-#{Random::Secure.hex(4)}", 0.0
      @accounts = [{id: "acc-1", name: "Mercury Checking", kind: "checking", status: "active"}]
      @transactions.clear
    end

    def pay(id : String, amount : Float64, on : Day, text : String? = "ACH", party = "Harbor Inn", status = "sent", began : Day = on) : Nil
      @transactions.reject! { |one| one["id"] == id }
      settled = "#{Dates::WIRE.format(on)}T15:04:05.123456Z" unless status == "pending"
      @transactions << JSON.parse({
        id: id, amount: amount, status: status, createdAt: "#{Dates::WIRE.format(began)}T10:00:00Z", postedAt: settled, bankDescription: text, counterpartyName: party,
      }.to_json).as_h
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      return say(401, {errors: {message: "Unauthorized"}}) unless bearer(asked) == TOKEN
      case asked.path
      when "/api/v1/organization" then say(200, {organization: {id: company, legalBusinessName: "Marsh Coffee LLC"}})
      when "/api/v1/accounts"     then say(200, {accounts: accounts.map { |one| shown(one) }, page: {nextPage: nil}})
      when %r{\A/api/v1/account/acc-1/transactions\z}
        since = Dates::WIRE.parse(asked.query["start"])
        listed = transactions.select { |one| Time.parse_rfc3339(one["createdAt"].as_s) >= since }.sort_by!(&.["createdAt"].as_s)
        say(200, {total: listed.size, transactions: listed.skip(asked.query["offset"].to_i).first({page, asked.query["limit"].to_i}.min)})
      else say(404, {errors: {message: "Not found"}})
      end
    end

    private def shown(account)
      account.merge({type: "mercury", accountNumber: "0001112223", currentBalance: balance})
    end
  end
end
