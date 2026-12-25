require "./begin_service"

module Northstar
  # Takes the answer somebody brings back from a service.
  class Connections::FinishService
    include Connections::Keeping

    # `realm` is the company, which only Intuit names.
    def call(state : String, code : String?, realm : String? = nil) : Connections::ShowResponse
      check_now
      service, sealed = take(state) || Northstar.refuse("link_gone", "This took too long, or was used before. Connect it again.")
      return finish_at_bank(Plaid::Visit.from_json(Sealed.open(sealed, BeginService.purpose(BeginService.digest(state))))) if sealed
      Northstar.refuse("not_connected", "Nothing was connected, because access was not allowed.") unless code
      case service
      when "quickbooks"
        keys = asking(service) { QuickBooks.keys_for(code, realm || raise Provider::Locked.new("QuickBooks did not say which company this is. Connect it again.")) }
        keep(service, keys, QuickBooks.new(keys), renew_at: Azu::Clock.now + QuickBooks::RENEWAL)
      when "xero"
        keys = asking(service) { Xero.keys_for(code) }
        keep(service, keys, Xero.new(keys, nil), renew_at: Azu::Clock.now + Xero::RENEWAL)
      else
        keys = asking(service) { Square.keys_for(code) }
        keep(service, keys, Square.new(keys, nil), renew_at: Azu::Clock.now + Square::RENEWAL)
      end
    end

    # The browser says nothing about what happened at the bank. Plaid is asked.
    private def finish_at_bank(visit : Plaid::Visit) : Connections::ShowResponse
      keys = asking("plaid") { visit.renews ? renewed_keys : Plaid.keys_from(visit) }
      Northstar.refuse("not_connected", "Nothing was connected, because signing in at the bank was not finished.") unless keys
      keep("plaid", keys, Plaid.new(keys, nil), fresh: !visit.renews)
    end

    # The same keys, if they open the door again.
    private def renewed_keys : Plaid::Keys?
      connection = Books.view(@member.org_id, &.connection("plaid")) || return
      keys = Connections.plaid_keys(@member.org_id, connection)
      keys if Plaid.new(keys, nil).signed_in?
    end

    # Of two who bring the same answer at once, one gets it.
    private def take(state : String) : {String, String?}?
      DATABASE.with_connection(&.query_one?(<<-SQL, BeginService.digest(state), @member.org_id, @member.id, Azu::Clock.now, as: {String, String?}))
        DELETE FROM connection_attempts WHERE digest = $1 AND org_id = $2 AND person_id = $3 AND expires_at > $4 RETURNING service, visit
        SQL
    end
  end
end
