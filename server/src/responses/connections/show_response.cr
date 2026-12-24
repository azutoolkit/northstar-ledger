module Northstar
  # What people may see of a connection. A bank's lines come in from the day `from` on, and `balance` is what it said it
  # holds. Its keys are not in here, and nothing says whether there are any.
  value Connections::ShowResponse, service : String, offered : Bool, sandbox : Bool, status : ConnectionStatus, account : String? = nil,
    place : String? = nil, places : Array(Place)? = nil, problem : String? = nil, by : String? = nil, connected_at : Time? = nil,
    worked_at : Time? = nil, from : Day? = nil, balance : Cents? = nil, revision : Int32 do
    def self.of(books : Books, service : String) : self
      offered, sandbox = Connections.offered?(service), Connections.sandbox?
      found = books.connection(service)
      if found.nil? || found.status.disconnected?
        return new(service: service, offered: offered, sandbox: sandbox, status: ConnectionStatus::DISCONNECTED, revision: found.try(&.revision) || 0)
      end
      new(
        service: service, offered: offered, sandbox: sandbox, status: found.status, account: found.account_name,
        place: (found.places.find { |place| place.id == found.place_id }.try(&.name) unless found.status.choosing?), places: (found.places if found.status.choosing?),
        problem: found.problem, by: books.people.find { |person| person.id == found.connected_by }.try(&.name),
        connected_at: found.connected_at, worked_at: found.worked_at,
        from: (found.status.choosing? ? Connections::BankStart.day(books) : found.reads_from if found.bank?), balance: found.balance, revision: found.revision,
      )
    end
  end
end
