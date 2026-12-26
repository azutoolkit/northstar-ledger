module Northstar
  # The one kind of job on the queue. It carries the number of an outbox row; what to do is in the row.
  struct OutboxJob
    include JoobQ::Job
    include Azu::Jobs::Traced

    QUEUE = "northstar"

    getter work_id : Int64

    def initialize(@work_id : Int64)
      @queue = QUEUE
    end

    def perform
      case Outbox.kind(work_id)
      when CheckoutWatching::KIND then return Outbox.attend(work_id) { |item| CheckoutWatching.perform(item) }
      when BankSync::KIND         then return Outbox.attend(work_id) { |item| BankSync.perform(item) }
      when LettingGo::KIND        then return Outbox.attend(work_id) { |item| LettingGo.perform(item) }
      when EntryExport::KIND      then return Outbox.attend(work_id) { |item| EntryExport.perform(item) }
      when PlaidTransfers::KIND   then return Outbox.attend(work_id) { |item| PlaidTransfers.perform(item) }
      when ProviderSync::KIND     then return Outbox.attend(work_id) { |item| ProviderSync.perform(item) }
      when Repeating::KIND        then return Outbox.attend(work_id) { |item| Repeating.perform(item) }
      when SalesReading::KIND     then return Outbox.attend(work_id) { |item| SalesReading.perform(item) }
      end
      Outbox.perform(work_id) { |item| OutboxJob.carry_out(item) }
    end

    def self.carry_out(item : WorkItem) : Nil
      case item.kind
      when "decision"         then tell_run(item)
      when Daily::KIND        then Daily.perform(item)
      when Mailing::KIND      then Mailing.perform(item)
      when BankMatching::KIND then BankMatching.perform(item)
      else                         raise "Unknown work: #{item.kind}"
      end
    end

    # A run Redis has forgotten, or that has ended, has nothing left to do.
    private def self.tell_run(item : WorkItem) : Nil
      Azu::Runs.client.signal(item.input["runId"].as_s, "decision", item.input["status"])
    rescue JoobQPro::Workflows::WorkflowNotFound
      nil
    end
  end
end
