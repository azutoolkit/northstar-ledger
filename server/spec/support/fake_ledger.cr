require "./fake_service"

module Northstar::Specs
  # Stands in for software that takes entries. It keeps books of its own, so an example can compare them with ours.
  abstract class FakeLedger < FakeService
    SECRET = "spec-accounting-app-secret"

    record Booked, id : String, mark : String, on : String, lines : Array({String, Int64}), text : String
    record Kept, id : String, name : String, kind : String, code : String

    getter journal = [] of Booked
    getter accounts = [] of Kept
    property currency = "USD"
    property company = "1"
    # How many answers get lost before anything is booked, and how many after.
    property lost_before = 0
    property lost_after = 0
    @refusal : Proc(Booked, String?)?
    # How many requests to send away with 429 first, and for how long.
    property busy = 0
    # The access that works now, and what gets the next one.
    @access = ""
    @renewal = ""
    @codes = Set(String).new

    abstract def service : String

    # The block says why it does not take an entry, or nil.
    def refuse(&block : Booked -> String?) : Nil
      @refusal = block
    end

    # Our accounts, as this service would list them by itself.
    abstract def standard : Array(Kept)

    def begin : Nil
      [journal, accounts, asked].each(&.clear)
      @currency, @company, @lost_before, @lost_after, @busy, @failures = "USD", Random::Secure.rand(100_000_000).to_s, 0, 0, 0, 0
      @refusal, @meanwhile = nil, nil
      @accounts.concat(standard)
    end

    def add(name : String, kind : String, code = "9#{accounts.size}") : Kept
      Kept.new("#{service}-#{accounts.size + 1}", name, kind, code).tap { |account| accounts << account }
    end

    # Somebody allowed access, and the browser is on its way back with this.
    def allow : String
      "code-#{Random::Secure.hex(6)}".tap { |code| @codes << code }
    end

    # Ends the access, as somebody at the company can.
    def lock_out : Nil
      @access = @renewal = ""
    end

    # What stands in each of its accounts, by name.
    def balances : Hash(String, Int64)
      names = accounts.to_h { |account| {account.id, account.name} }
      sums = Hash(String, Int64).new(0_i64)
      journal.flat_map(&.lines).each { |(id, amount)| sums[names[id]] += amount }
      sums.reject { |_, sum| sum == 0 }
    end

    # Books it, or answers why not. The block says how a repeated request is answered.
    private def book(mark : String, on : String, lines : Array({String, Int64}), text : String) : Booked | String?
      if @lost_before > 0
        @lost_before -= 1
        return
      end
      entry = Booked.new((1000 + journal.size).to_s, mark, on, lines, text)
      problem = @refusal.try(&.call(entry))
      return problem if problem
      raise "This entry does not balance" unless lines.sum(0_i64) { |(_, amount)| amount } == 0
      raise "There is no such account" unless lines.all? { |(id, _)| accounts.any? { |account| account.id == id } }
      journal << entry
      if @lost_after > 0
        @lost_after -= 1
        return
      end
      entry
    end

    private def cents(amount : JSON::Any) : Int64
      (amount.as_f? || amount.as_i64.to_f).*(100).round.to_i64
    end

    # Each token works until the next one is asked for.
    private def token(asked : Asked) : {Int32, JSON::Any}
      form = URI::Params.parse(asked.body)
      return say(401, {error: "invalid_client"}) unless asked.headers["Authorization"]? == "Basic #{Base64.strict_encode("#{app_id}:#{SECRET}")}"
      known = form["grant_type"] == "refresh_token" ? !@renewal.empty? && form["refresh_token"]? == @renewal : @codes.delete(form["code"]?.to_s)
      return say(400, {error: "invalid_grant"}) unless known
      @access, @renewal = new_access, "renewal-#{Random::Secure.hex(8)}"
      say(200, {access_token: @access, refresh_token: @renewal, expires_in: 1800, token_type: "bearer"})
    end

    private def app_id : String
      ""
    end

    private def new_access : String
      "access-#{Random::Secure.hex(8)}"
    end
  end
end
