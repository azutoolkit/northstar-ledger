require "./spec_helper"

# Who waits for whom. Each fiber has a connection of its own, as two requests or two workers have.
module Northstar::Specs
  # Long enough for whoever is not held up to be done.
  A_MOMENT = 300.milliseconds

  # Starts the block and says when it has ended.
  private def self.beside(&block : -> T) : Channel(T) forall T
    ended = Channel(T).new(1)
    spawn { ended.send block.call }
    ended
  end

  private def self.ended?(work : Channel) : Bool
    select
    when work.receive then true
    when timeout(A_MOMENT) then false
    end
  end

  # Does the block while somebody else has these books open for a change.
  private def self.while_changing(org_id : Int64, &) : Nil
    inside, go = Channel(Nil).new, Channel(Nil).new
    first = beside do
      Books.change(org_id) do
        inside.send nil
        go.receive
      end
    end
    inside.receive
    yield
    go.send nil
    first.receive
  end

  describe "Two at once" do
    it "change one company one after the other" do
      org_id = Company.new.org_id
      second = nil
      while_changing(org_id) do
        second = beside { Books.change(org_id) { nil } }
        ended?(second).should be_false
      end
      ended?(second.as(Channel(Nil))).should be_true
    end

    it "do not wait for another company, nor for somebody who only looks" do
      org_id, other = Company.new.org_id, Company.new.org_id
      while_changing(org_id) do
        ended?(beside { Books.change(other) { nil } }).should be_true
        ended?(beside { Books::SnapshotReader.read(org_id) }).should be_true
      end
    end

    it "never do the same work" do
      org_id = Company.new.org_id
      Outbox.add(org_id, "spec", "once").should be_true
      Outbox.add(org_id, "spec", "once").should be_false
      id = Records::OutboxJob.of(org_id).where(kind: "spec").first!.id.as(Int64)
      begun = 0
      Outbox.perform(id) do
        begun += 1
        # Another worker passes over it, and waits for nothing.
        beside { Outbox.perform(id) { begun += 1 } }.receive.should be_false
      end.should be_true
      Outbox.perform(id) { begun += 1 }.should be_false
      begun.should eq 1
    end

    it "never hand over the same work" do
      org_id = Company.new.org_id
      20.times { |index| Outbox.add(org_id, "spec", "row-#{index}") }
      handed = [] of Int64
      workers = Array.new(4) { beside { Outbox.hand_over { |item| handed << item.id if item.org_id == org_id && item.kind == "spec" } } }
      workers.each &.receive
      handed.size.should eq 20
      handed.uniq.size.should eq 20
    end
  end

  describe "A report" do
    it "does not see what changes while it reads" do
      org_id = Company.new.org_id
      customer = Customer.new(id: "late", name: "Late Customer", terms_days: 30, email: nil, address: nil)
      changed = false
      # Right after the reader's first look at the company, somebody adds a customer.
      CQL::Telemetry.subscribe("a change meanwhile") do |event|
        next if changed || !event.sql.includes?("FROM organizations")
        changed = true
        beside { Books.change(org_id, &.add_customer(customer)) }.receive
      end
      read = begin
        Books::SnapshotReader.read(org_id)
      ensure
        CQL::Telemetry.unsubscribe("a change meanwhile")
      end
      changed.should be_true
      read.customers.map(&.id).should_not contain("late")
      Books::SnapshotReader.read(org_id).customers.map(&.id).should contain("late")
    end
  end
end
