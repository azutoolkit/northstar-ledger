module Northstar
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
      Records::OutboxJob.add_new(org_id, by: {:kind, :key}, kind: kind, key: key, input: JSON.parse(input.to_json))
    end

    # Hands every row that is due to the block. The claim is committed first: a job that starts at once must find its
    # row free. A row the block fails on is tried again soon, and holds up no other.
    def hand_over(& : WorkItem ->) : Int32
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
    def perform(id : Int64, & : WorkItem ->) : Bool
      DATABASE.transaction do
        next false unless item = Records::OutboxJob.open.query.where(id: id).lock(skip_locked: true).first(as: WorkItem)
        yield item
        close(id)
        true
      end || false
    end

    # For work that asks somebody outside. It gets no transaction, or whatever it writes would lock a company's books
    # until the last answer came. So it may run twice at once, and has to bear that. The block answers how long to wait
    # until it is done again, or nil when it is done for good.
    def attend(id : Int64, & : WorkItem -> Time::Span?) : Bool
      return false unless item = Records::OutboxJob.open.where(id: id).first(as: WorkItem)
      again = yield item
      again ? put_off(item, again) : close(id)
      true
    end

    # Somebody waits for work that is put off. Belongs in the transaction with what they changed.
    def hurry(org_id : Int64, kind : String) : Nil
      Queries::Work.hurry(org_id, kind)
    end

    def kind(id : Int64) : String?
      Records::OutboxJob.numbered(id).try(&.kind)
    end

    # Whether a row is what somebody claims. Runs carry its number through Redis, which is trusted with nothing else.
    def belongs?(id : Int64, org_id : Int64, kind : String, input : Hash(String, String)) : Bool
      Records::OutboxJob.of(org_id).where(id: id, kind: kind).where("input @> CAST(? AS jsonb)", input.to_json).exists?
    end

    def close(id : Int64) : Nil
      Queries::Work.close(id)
    end

    # SKIP LOCKED: several workers share the list without waiting for each other.
    private def claim : Array(WorkItem)
      DATABASE.transaction do
        items = Records::OutboxJob.open.query.where("hand_over_at <= now()").order(id: :asc).limit(BATCH).lock(skip_locked: true).all(as: WorkItem)
        items.each { |item| due_in(item, wait(item), attempt: 1) }
        items
      end || [] of WorkItem
    end

    private def due_in(item : WorkItem, wait : Time::Span, attempt : Int32 = 0) : Nil
      Queries::Work.hand_over_in(item.id, wait, attempt)
    end

    # It went well, so what follows starts counting afresh.
    private def put_off(item : WorkItem, wait : Time::Span) : Nil
      Queries::Work.start_over_in(item.id, wait)
    end

    private def wait(item : WorkItem) : Time::Span
      Math.min(PATIENCE * (2 ** Math.min(item.attempts, 8)), MAX_PATIENCE)
    end
  end
end
