module Northstar
  # Sends payments through Plaid and follows what becomes of them. Its row stays open for good.
  module PlaidTransfers
    extend self

    KIND = "plaid-money"

    # From now on, or at once if it goes on already. Belongs in the transaction that gives it something to do.
    def hurry(org_id : Int64) : Nil
      Outbox.add(org_id, KIND, KIND)
      Outbox.hurry(org_id, KIND)
    end

    # For the company the server names, also before it pays anybody: money may be moved there first.
    def plan : Nil
      org_id = Azu::Env.fetch?("PLAID_TRANSFER_COMPANY").try(&.to_i64?) || return
      return unless Connections::PlaidTransfer.for?(org_id)
      DATABASE.with_connection(&.exec("INSERT INTO job_outbox (org_id, kind, key, input) SELECT id, $2, $2, '{}' FROM organizations WHERE id = $1 ON CONFLICT DO NOTHING", org_id, KIND))
    end

    def perform(item : WorkItem) : Time::Span
      Transfers::RunService.new(item.org_id).call
    end
  end
end
