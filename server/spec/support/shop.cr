require "./billing"
require "./services"

module Northstar::Specs
  # An office that is connected to a service, and what its customers, its worker and its books do.
  class Shop < Billing
    getter token : String

    def initialize(@service : String = "square")
      super()
      @token = link
      connect
    end

    def connect : Nil
      return connect_paypal if @service == "paypal"
      state = URI.parse(@visitor.send("/v1/connections/square/begin")[1]["address"].as_s).query_params["state"]
      @visitor.send("/v1/connections/finish", {state: state, code: SQUARE.allow})[0].should eq 200
    end

    private def connect_paypal : Nil
      @visitor.send("/v1/connections/paypal", {clientId: FakePayPal::ID, secret: FakePayPal::SECRET})[0].should eq 200
    end

    def pay(token : String = @token) : {Int32, JSON::Any}
      Visitor.new.send("/v1/shared-invoices/pay", {token: token, service: @service})
    end

    def confirm : JSON::Any
      Visitor.new.send("/v1/shared-invoices/confirm", {token: @token})[1]
    end

    # Opens the page and pays there. Answers what Square calls the payment.
    def paid(token : String = @token) : String
      pay(token)[0].should eq 200
      return PAYPAL.agree if @service == "paypal"
      SQUARE.pay
    end

    # What the worker does with every row of a kind. Answers how long it waits with each.
    def watch : Array(Time::Span?)
      work_of("checkout").map { |item| done(item, CheckoutWatching.perform(item)) }
    end

    def sync : Array(Time::Span?)
      work_of("service").map { |item| done(item, ProviderSync.perform(item)) }
    end

    private def done(item : WorkItem, again : Time::Span?) : Time::Span?
      Outbox.close(item.id) unless again
      again
    end

    def payout : Payout
      books(&.waiting_payouts).first
    end

    def movements : Array(Movement)
      ids = DATABASE.with_connection(&.query_all("SELECT id FROM movements WHERE org_id = $1 ORDER BY position", @office.org_id, as: String))
      ids.map { |id| books(&.movement(id)).as(Movement) }
    end

    def problems : Array(String)
      Books::CheckService.problems(@office.org_id)
    end

    def connection : Connection
      books(&.connection(@service)).as(Connection)
    end
  end
end
