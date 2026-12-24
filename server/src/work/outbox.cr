require "../db/schema"

module Northstar
  # Something to do after a change to the books. `Outbox.add` belongs in the transaction that makes the change.
  value WorkItem, id : Int64, org_id : Int64, kind : String, key : String, input : JSON::Any, attempts : Int32
end

module Northstar::Work
  alias Item = WorkItem

  # The list of work, kept in PostgreSQL. Redis only carries the number of a row; whether its work is done is written
  # here, so an empty Redis delays work and loses none.
  module Outbox
    extend self

    BATCH = 50
    # How long the worker gets before a row that is still open is handed over again.
    PATIENCE     = 10.minutes
    MAX_PATIENCE = 1.day
    SOON         = 10.seconds

    Log = ::Log.for("northstar.work")

    # The same key never asks for the same work twice.
    def add(org_id : Int64, kind : String, key : String, input = {} of String => String) : Bool
      sql = "INSERT INTO job_outbox (org_id, kind, key, input) VALUES ($1, $2, $3, $4::jsonb) ON CONFLICT DO NOTHING"
      DATABASE.with_connection(&.exec(sql, org_id, kind, key, input.to_json)).rows_affected == 1
    end

    # Hands every row that is due to the block. The claim is committed first: a job that starts at once must find its
    # row free. A row the block fails on is tried again soon, and holds up no other.
    def hand_over(& : Item ->) : Int32
      items = claim
      items.each do |item|
        yield item
      rescue ex
        Log.error(exception: ex) { "Work #{item.id} (#{item.kind}) could not be handed over" }
        due_in(item, SOON)
      end
      items.size
    end

    # Does a row's work and closes the row, in one transaction. A row that is closed, or in another worker's hands, is
    # left alone.
    def perform(id : Int64, & : Item ->) : Bool
      DATABASE.transaction do
        sql = "#{COLUMNS} WHERE id = $1 AND done_at IS NULL FOR UPDATE SKIP LOCKED"
        next false unless item = DATABASE.with_connection(&.query_one?(sql, id, as: Item))
        yield item
        close(id)
        true
      end || false
    end

    # Whether a row is what somebody claims. Runs carry its number through Redis, which is trusted with nothing else.
    def belongs?(id : Int64, org_id : Int64, kind : String, input : Hash(String, String)) : Bool
      sql = "SELECT EXISTS (SELECT 1 FROM job_outbox WHERE id = $1 AND org_id = $2 AND kind = $3 AND input @> $4::jsonb)"
      DATABASE.with_connection(&.query_one(sql, id, org_id, kind, input.to_json, as: Bool))
    end

    def close(id : Int64) : Nil
      DATABASE.with_connection(&.exec("UPDATE job_outbox SET done_at = now() WHERE id = $1", id))
    end

    COLUMNS = "SELECT id, org_id, kind, key, input, attempts FROM job_outbox"

    # SKIP LOCKED: several workers share the list without waiting for each other.
    private def claim : Array(Item)
      DATABASE.transaction do
        sql = "#{COLUMNS} WHERE done_at IS NULL AND hand_over_at <= now() ORDER BY id LIMIT #{BATCH} FOR UPDATE SKIP LOCKED"
        items = DATABASE.with_connection(&.query_all(sql, as: Item))
        items.each { |item| due_in(item, wait(item), attempt: 1) }
        items
      end || [] of Item
    end

    private def due_in(item : Item, wait : Time::Span, attempt : Int32 = 0) : Nil
      sql = "UPDATE job_outbox SET attempts = attempts + $3, hand_over_at = now() + make_interval(secs => $2) WHERE id = $1"
      DATABASE.with_connection(&.exec(sql, item.id, wait.total_seconds, attempt))
    end

    private def wait(item : Item) : Time::Span
      Math.min(PATIENCE * (2 ** Math.min(item.attempts, 8)), MAX_PATIENCE)
    end
  end
end
