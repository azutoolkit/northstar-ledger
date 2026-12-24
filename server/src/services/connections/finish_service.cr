require "./begin_service"

module Northstar
  # Takes the answer somebody brings back from a service.
  class Connections::FinishService
    include Connections::Keeping

    def call(state : String, code : String) : Connections::ShowResponse
      check_now
      service = take(state) || Northstar.refuse("link_gone", "This took too long, or was used before. Connect it again.")
      keys = asking(service) { Square.keys_for(code) }
      keep(service, keys, Square.new(keys, nil), renew_at: Azu::Clock.now + Square::RENEWAL)
    end

    # Of two who bring the same answer at once, one gets it.
    private def take(state : String) : String?
      DATABASE.with_connection(&.query_one?(<<-SQL, BeginService.digest(state), @member.org_id, @member.id, Azu::Clock.now, as: String))
        DELETE FROM connection_attempts WHERE digest = $1 AND org_id = $2 AND person_id = $3 AND expires_at > $4 RETURNING service
        SQL
    end
  end
end
