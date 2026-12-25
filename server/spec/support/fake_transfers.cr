require "./fake_plaid"

module Northstar::Specs
  # The part of Plaid that pays: a balance, the money between it and the bank, permissions and payments. What happens there is told
  # as a list of events, as Plaid does.
  class FakePlaid
    record Permission, key : String, amount : Int64, holder : String, klass : String, account : String
    record Payment, id : String, permission : String, amount : Int64, description : String, at : Time

    class Sweep
      getter id : String = "#{Random::Secure.hex(4)}-#{Random::Secure.hex(4)}"
      getter key : String?
      # As Plaid counts: below zero left the bank.
      getter amount : Int64
      getter description : String?
      getter at : Time = Azu::Clock.now
      property status = "pending"

      def initialize(@amount, @description = nil, @key = nil)
      end
    end

    property available = 0_i64
    getter events = [] of NamedTuple(event_id: Int32, event_type: String, transfer_id: String, sweep_id: String?, failure_reason: NamedTuple(ach_return_code: String, description: String)?)
    getter permissions = {} of String => FakePlaid::Permission
    getter payments = [] of FakePlaid::Payment
    getter sweeps = [] of FakePlaid::Sweep
    # What it says to the next permissions, instead of looking at the balance.
    property decision : {String, String?}? = nil
    # Paths it refuses, and why.
    getter refusals = {} of String => String
    # Paths whose answer is lost after everything was done.
    getter lost = [] of String
    # Accesses to vendors' accounts that ended.
    getter gone = [] of String

    def begin_transfers : Nil
      [events, permissions, payments, sweeps, refusals, lost, gone].each(&.clear)
      @available, @decision = 0_i64, nil
    end

    def tell(kind : String, transfer_id = "", sweep_id : String? = nil, reason : String? = nil) : Nil
      failure = {ach_return_code: "R03", description: reason} if reason
      @events << {event_id: events.size + 1, event_type: kind, transfer_id: transfer_id, sweep_id: sweep_id, failure_reason: failure}
    end

    # The money of a deposit is there, or never comes.
    def become(sweep : FakePlaid::Sweep, status : String) : Nil
      sweep.status = status
      @available -= sweep.amount if status == "funds_available"
      tell("sweep.#{status}", sweep_id: sweep.id)
    end

    # Somebody moves money in Plaid's dashboard. Above zero goes to the bank.
    def move(amount : Int64) : FakePlaid::Sweep
      sweep = Sweep.new(amount)
      sweeps << sweep
      @available -= amount if amount > 0
      tell("sweep.pending", sweep_id: sweep.id)
      sweep
    end

    def come_back(payment : FakePlaid::Payment, kind = "returned", reason = "No account or unable to locate account") : Nil
      @available += payment.amount
      tell(kind, payment.id, reason: reason)
    end

    # Nil when it is about something else.
    private def transfers(path : String, body : JSON::Any) : {Int32, JSON::Any}?
      return unless path.starts_with?("/transfer/")
      if code = refusals[path]?
        return refuse("TRANSFER_ERROR", code)
      end
      return refuse("INVALID_INPUT", "INVALID_ACCESS_TOKEN") if body["access_token"]?.try(&.as_s).in?(gone)
      answer = carry_out(path, body)
      lost.delete_at(lost.index!(path)) && return {500, JSON.parse("{}")} if path.in?(lost)
      answer
    end

    private def carry_out(path : String, body : JSON::Any) : {Int32, JSON::Any}
      case path
      when "/transfer/migrate_account"      then say(200, {access_token: "pay-#{body["routing_number"].as_s}/#{body["account_number"].as_s}#{"-anew" unless gone.empty?}", account_id: body["account_type"].as_s})
      when "/transfer/authorization/create" then permit(body)
      when "/transfer/create"               then pay(body)
      when "/transfer/list"                 then say(200, {transfers: listed(payments, body).map { |one| {id: one.id, authorization_id: one.permission} }})
      when "/transfer/ledger/get"           then say(200, {balance: {available: dollars(available), pending: "0.00"}})
      when "/transfer/ledger/deposit"       then deposit(body)
      when "/transfer/sweep/get"            then say(200, {sweep: shown(sweeps.find!(&.id.==(body["sweep_id"].as_s)))})
      when "/transfer/sweep/list"           then say(200, {sweeps: listed(sweeps, body).map { |one| shown(one) }})
      when "/transfer/event/sync"           then news(body)
      else                                       refuse("INVALID_REQUEST", "NOT_FOUND")
      end
    end

    private def permit(body : JSON::Any) : {Int32, JSON::Any}
      amount, key = cents(body["amount"].as_s), body["idempotency_key"].as_s
      if found = permissions.find { |_, one| one.key == key }
        return say(200, {authorization: {id: found[0], decision: "approved", decision_rationale: nil}})
      end
      decided = decision || (amount > available ? {"declined", "NSF"} : nil)
      return say(200, {authorization: {id: "no-#{Random::Secure.hex(4)}", decision: decided[0], decision_rationale: {code: decided[1]}}}) if decided
      id = "auth-#{Random::Secure.hex(6)}"
      permissions[id] = Permission.new(key, amount, body["user"]["legal_name"].as_s, body["ach_class"].as_s, body["access_token"].as_s)
      say(200, {authorization: {id: id, decision: "approved", decision_rationale: nil}})
    end

    private def pay(body : JSON::Any) : {Int32, JSON::Any}
      permission = body["authorization_id"].as_s
      return refuse("INVALID_INPUT", "UNKNOWN_AUTHORIZATION") unless permissions.has_key?(permission)
      payment = payments.find(&.permission.==(permission))
      unless payment
        payment = Payment.new("tr-#{Random::Secure.hex(6)}", permission, cents(body["amount"].as_s), body["description"].as_s, Azu::Clock.now)
        payments << payment
        @available -= payment.amount
        tell("pending", payment.id)
      end
      say(200, {transfer: {id: payment.id, authorization_id: permission}})
    end

    private def deposit(body : JSON::Any) : {Int32, JSON::Any}
      key = body["idempotency_key"].as_s
      sweep = sweeps.find(&.key.==(key)) || Sweep.new(-cents(body["amount"].as_s), body["description"].as_s, key).tap do |made|
        sweeps << made
        tell("sweep.pending", sweep_id: made.id)
      end
      say(200, {sweep: shown(sweep)})
    end

    private def news(body : JSON::Any) : {Int32, JSON::Any}
      after = events.select(&.[:event_id].>(body["after_id"].as_i))
      # Few at a time, so that whoever reads has to ask again.
      say(200, {transfer_events: after.first(3), has_more: after.size > 3})
    end

    private def listed(all : Array(T), body : JSON::Any) : Array(T) forall T
      all.select(&.at.>=(Time.parse_rfc3339(body["start_date"].as_s))).skip(body["offset"].as_i).first(body["count"].as_i)
    end

    private def shown(sweep : FakePlaid::Sweep)
      {id: sweep.id, amount: dollars(sweep.amount), created: sweep.at.to_rfc3339, status: sweep.status, description: sweep.description, trigger: sweep.key ? "manual" : "incoming"}
    end

    private def dollars(cents : Int64) : String
      "#{"-" if cents < 0}#{cents.abs // 100}.#{(cents.abs % 100).to_s.rjust(2, '0')}"
    end

    private def cents(dollars : String) : Int64
      raise "Plaid takes two digits after the point, not #{dollars}" unless dollars.matches?(/\A\d+\.\d\d\z/)
      dollars.delete('.').to_i64
    end
  end
end
