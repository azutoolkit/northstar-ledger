require "./keeping"

module Northstar
  # Says which of several places the books are for, and for a bank from which day on.
  class Connections::ChoosePlaceService
    include Connections::Keeping

    def call(service : String, place_id : String, revision : Int32, from : Day? = nil) : Connections::ShowResponse
      change do |books|
        connection = books.connection(service) || Northstar.refuse("not_found", "This is not connected.")
        Northstar.refuse("stale", "This changed while you were looking. Review it again.") if connection.revision != revision
        Northstar.refuse("wrong_state", "This is chosen already. To change it, disconnect first.") unless connection.status.choosing?
        Northstar.refuse("invalid_input", "This is not in your account.") unless connection.places.any? { |place| place.id == place_id }
        chosen = connection.copy_with(place_id: place_id, status: ConnectionStatus::CONNECTED, revision: revision + 1)
        # Another location has a balance of its own, and its past is not in these books.
        chosen = chosen.copy_with(began_at: books.now, synced_until: nil) if connection.place_id != place_id
        chosen = chosen.copy_with(reads_from: first_day(books, from), cursor: nil, balance: nil, synced_until: nil) if chosen.bank?
        books.save_connection(chosen)
        Connections.begin_reading(books, chosen)
        Connections::ShowResponse.of(books, service)
      end
    end

    private def first_day(books : Books, from : Day?) : Day
      BankStart.day(books) || BankStart.choose(books, from || Northstar.refuse("invalid_input", "Choose the day from which lines should come in."))
    end
  end
end
