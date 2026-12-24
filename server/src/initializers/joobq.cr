module Northstar
  # The one queue. Only the worker calls this: everybody else writes to the outbox.
  def self.configure_jobs : Nil
    JoobQ.configure do |config|
      config.rest_api_enabled = false
      queue OutboxJob::QUEUE, 4, OutboxJob
    end
    Azu::Jobs.install
  end
end
