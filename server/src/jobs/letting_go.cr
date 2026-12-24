module Northstar
  # Gives an access back where it costs money until the service has confirmed that it is over. Its keys are kept, sealed,
  # until then, and for nothing else.
  module LettingGo
    extend self

    KIND     = "let-go"
    SERVICES = %w[plaid]

    # Belongs in the transaction that ends the connection. Answers its name.
    def later(org_id : Int64, service : String, sealed_keys : String) : String
      id = Random::Secure.hex(8)
      DATABASE.insert.into(:accesses_ending).values(org_id: org_id, id: id, service: service, sealed_keys: sealed_keys).commit
      Outbox.add(org_id, KIND, "#{KIND}-#{id}", {id: id})
      id
    end

    def perform(item : WorkItem) : Time::Span?
      1.hour unless now(item.org_id, item.input["id"].as_s)
    end

    # Whether it is over.
    def now(org_id : Int64, id : String) : Bool
      ending = DATABASE.with_connection(&.query_one?("SELECT service, sealed_keys FROM accesses_ending WHERE org_id = $1 AND id = $2", org_id, id, as: {String, String}))
      return true unless ending
      return false unless Connections.provider(org_id, ending[0], ending[1]).revoke
      DATABASE.with_connection(&.exec("DELETE FROM accesses_ending WHERE org_id = $1 AND id = $2", org_id, id))
      true
    rescue ex : Connections::Provider::Silent | Connections::Provider::Locked
      Outbox::Log.warn { "An access is not given back yet: #{ex.message}" }
      false
    end
  end
end
