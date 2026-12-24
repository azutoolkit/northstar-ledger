require "digest/sha256"
require "./schema"

module Northstar
  # Counts what may only be tried so often. PostgreSQL keeps the counts, so every server process sees the same ones.
  module Attempts
    extend self

    WINDOW = 15.minutes

    class TooMany < Exception
      getter wait : Int32

      def initialize(@wait : Int32)
        super("Too many attempts. Try again in #{(wait / 60).ceil.to_i} minutes.")
      end
    end

    # Counts one, and raises when that is more than `limit` in a quarter of an hour.
    def count(kind : String, who : String, limit : Int32) : Nil
      now = Azu::Clock.now
      count, resets_at = DATABASE.with_connection(&.query_one(<<-SQL, key(kind, who), now, now + WINDOW, as: {Int32, Time}))
        INSERT INTO attempts (key, count, resets_at) VALUES ($1, 1, $3)
        ON CONFLICT (key) DO UPDATE SET
          count = CASE WHEN attempts.resets_at <= $2 THEN 1 ELSE LEAST(attempts.count, 1000000) + 1 END,
          resets_at = CASE WHEN attempts.resets_at <= $2 THEN $3 ELSE attempts.resets_at END
        RETURNING count, resets_at
        SQL
      raise TooMany.new((resets_at - now).total_seconds.ceil.to_i) if count > limit
    end

    def forget(kind : String, who : String) : Nil
      DATABASE.with_connection(&.exec("DELETE FROM attempts WHERE key = $1", key(kind, who)))
    end

    def clean_up : Nil
      DATABASE.with_connection(&.exec("DELETE FROM attempts WHERE resets_at <= $1", Azu::Clock.now))
    end

    # Addresses are personal, and their digest counts just as well.
    private def key(kind : String, who : String) : String
      "#{kind}/#{Digest::SHA256.hexdigest(who)}"
    end
  end
end
