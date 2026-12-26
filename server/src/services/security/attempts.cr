require "digest/sha256"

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
      count, resets_at = Queries::SignIn.count_attempt(key(kind, who), now, now + WINDOW)
      raise TooMany.new((resets_at - now).total_seconds.ceil.to_i) if count > limit
    end

    def forget(kind : String, who : String) : Nil
      Records::Attempt.forget(key(kind, who))
    end

    def clean_up : Nil
      Records::Attempt.remove_past(Azu::Clock.now)
    end

    # Addresses are personal, and their digest counts just as well.
    private def key(kind : String, who : String) : String
      "#{kind}/#{Digest::SHA256.hexdigest(who)}"
    end
  end
end
