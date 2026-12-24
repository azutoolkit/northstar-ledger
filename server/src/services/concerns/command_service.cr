module Northstar
  # What does one thing to the books. It is given the books already locked, so it opens no transaction for itself.
  module CommandService
    def initialize(@books : Books, @actor_id : String, @now : Time)
    end

    private def journal : JournalPoster
      JournalPoster.new(@books, @actor_id, @now)
    end
  end
end
