module Northstar
  # Reads what happened at Plaid, and brings it into the books. Nothing is locked while Plaid answers.
  class Transfers::FollowService
    AGENT = Checkouts::ConfirmService::AGENT
    # A payment that left and came to nothing, whenever that turned out.
    BACK       = %w[returned failed cancelled]
    MOST_PAGES = 200

    def initialize(@org_id : Int64)
    end

    # The first time, only how far it is. What lies at Plaid then was not moved from here.
    def begin : Nil
      last = 0_i64
      each_page(last) { |events| last = events.max_of(&.id) }
      available = Connections::PlaidTransfer.available
      Books.view(@org_id, &.begin_plaid_money(last, available))
    end

    # What is new is written in one piece with how far that was.
    def read : Nil
      last = Books.view(@org_id, &.plaid_money_row).try(&.last_event) || return
      each_page(last) do |events|
        moved = events.select(&.kind.starts_with?("sweep.")).compact_map(&.sweep_id).uniq!.compact_map { |id| Connections::PlaidTransfer.sweep(id) }
        Books.change(@org_id) do |books|
          moved.each { |one| Transfers::MoveService.new(books, AGENT, books.now).call(one) }
          events.each do |event|
            next unless event.kind.in?(BACK) && (id = event.transfer_id)
            Transfers::NoteService.new(books, AGENT, books.now).came_back(id, event.reason)
          end
          books.read_plaid_until(events.max_of(&.id))
        end
      end
    end

    def balance : Cents
      available = Connections::PlaidTransfer.available
      Books.change(@org_id, &.save_plaid_balance(available))
      available
    end

    private def each_page(last : Int64, & : Array(Connections::PlaidTransfer::Event) ->) : Nil
      MOST_PAGES.times do
        events, more = Connections::PlaidTransfer.events(last)
        return if events.empty?
        yield events
        last = events.max_of(&.id)
        return unless more
      end
      raise Connections::Provider::Silent.new("Plaid did not come to an end")
    end
  end
end
