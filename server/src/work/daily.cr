require "../db/accounts"
require "./mailing"
require "./reminders"

module Northstar::Work
  # What every company needs once a day.
  module Daily
    extend self

    KIND = "daily"
    # In UTC: the start of the working day on the American east coast.
    MORNING = 13

    # Writes down today's work for every company that does not have it yet. The key holds the date, so it does not matter
    # how often or from how many workers this is called. Sample companies stand still in time and have no days.
    def plan(now : Time = Azu::Clock.now.to_utc) : Nil
      return if now.hour < MORNING
      DATABASE.with_connection(&.exec(<<-SQL, KIND, "#{KIND}-#{Dates::WIRE.format(now)}"))
        INSERT INTO job_outbox (org_id, kind, key, input)
        SELECT id, $1, $2, '{}' FROM organizations WHERE fixed_now IS NULL ON CONFLICT DO NOTHING
        SQL
    end

    def perform(item : Item) : Nil
      Access.clean_up
      Attempts.clean_up
      Books.change(item.org_id) do |books|
        books.open_months_ahead
        Reminders.new(books).plan
      end
    end
  end
end
