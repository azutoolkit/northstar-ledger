require "./keeping"

module Northstar
  # Says which of several places the books are for.
  class Connections::ChoosePlaceService
    include Connections::Keeping

    def call(service : String, place_id : String, revision : Int32) : Connections::ShowResponse
      change do |books|
        connection = books.connection(service) || Northstar.refuse("not_found", "This is not connected.")
        Northstar.refuse("stale", "This changed while you were looking. Review it again.") if connection.revision != revision
        Northstar.refuse("wrong_state", "The location is chosen already. To change it, disconnect first.") unless connection.status.choosing?
        Northstar.refuse("invalid_input", "This location is not in your account.") unless connection.places.any? { |place| place.id == place_id }
        chosen = connection.copy_with(place_id: place_id, status: ConnectionStatus::CONNECTED, revision: revision + 1)
        # Another location has a balance of its own, and its past is not in these books.
        chosen = chosen.copy_with(began_at: books.now, synced_until: nil) if connection.place_id != place_id
        books.save_connection(chosen)
        ProviderSync.begin(books, chosen)
        Connections::ShowResponse.of(books, service)
      end
    end
  end
end
