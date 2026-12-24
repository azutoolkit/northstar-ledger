require "./job"

module Northstar::Work
  # The process that does the work: it hands the outbox over to JoobQ, and runs the jobs and the workflows.
  class Worker
    Log  = ::Log.for("northstar.work")
    IDLE = 500.milliseconds
    # How often to look whether a new day has begun.
    PLANNING = 1.minute

    def self.configure : Nil
      JoobQ.configure do |config|
        config.rest_api_enabled = false
        queue Job::QUEUE, 4, Job
      end
      Azu::Jobs.install
      # As the server does when it starts: a mail that is only logged is lost.
      return unless Azu.strict_environment? && Azu::Mail.config.transport.is_a?(Azu::Mail::Transport::Log | Azu::Mail::Transport::Memory)
      raise "Set MAIL_URL to a mail server. Without one, reminders and invitations would be lost."
    end

    def initialize
      @stopping = Channel(Nil).new
      @stopped = Channel(Nil).new
      @workflows = Azu::Runs.worker(activity_workers: 4, orchestrators: 1)
    end

    def start : Nil
      @workflows.start
      spawn(name: "joobq") { JoobQ.forge(trap_signals: false) }
      spawn(name: "outbox") { hand_over }
      spawn(name: "days") { plan_days }
    end

    # Work in progress gets time to finish. What does not is still open in the outbox.
    def stop : Nil
      @stopping.close
      @stopped.receive?
      @workflows.stop
      JoobQ.shutdown
    end

    private def plan_days : Nil
      until @stopping.closed?
        begin
          Daily.plan
        rescue ex
          Log.error(exception: ex) { "Today's work could not be written down. Trying again." }
        end
        select
        when @stopping.receive?
        when timeout(PLANNING)
        end
      end
    end

    private def hand_over : Nil
      until @stopping.closed?
        handed_over = begin
          Outbox.hand_over { |item| item.kind == "intake" ? BillIntake.start(item) : JoobQ.enqueue(Job.new(item.id)) }
        rescue ex
          Log.error(exception: ex) { "The outbox could not be handed over. Trying again." }
          0
        end
        next if handed_over == Outbox::BATCH
        select
        when @stopping.receive?
        when timeout(IDLE)
        end
      end
    ensure
      @stopped.close
    end
  end
end
