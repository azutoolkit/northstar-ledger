require "./billing"
require "./services"

module Northstar::Specs
  # An office with a bank to connect, and what its worker does.
  class Banked < Billing
    getter today : Day = Dates.of(Azu::Clock.now)

    def hand_over(token : String = FakeMercury::TOKEN) : {Int32, JSON::Any}
      @visitor.send("/v1/connections/mercury", {token: token})
    end

    def choose(from : Day? = nil, account = "acc-1") : {Int32, JSON::Any}
      body = {placeId: account, revision: connection.revision, from: from.try { |day| Dates::WIRE.format(day) }}
      @visitor.send("/v1/connections/#{connection.service}/place", body)
    end

    def connect(from : Day = today - 5.days) : Nil
      hand_over[0].should eq 200
      choose(from)[0].should eq 200
    end

    def sync : Array(Time::Span?)
      work_of("bank").map do |item|
        BankSync.perform(item).tap { |again| Outbox.close(item.id) unless again }
      end
    end

    def connection : Connection
      books(&.connections.find(&.bank?)).as(Connection)
    end

    def lines : Array(BankLine)
      books(&.bank_lines_between(today - 900.days, today + 9.days)).sort_by(&.on)
    end

    def balance : Cents
      books(&.organization.bank_balance)
    end

    def problems : Array(String)
      Books::CheckService.problems(@office.org_id)
    end
  end
end
