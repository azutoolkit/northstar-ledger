module Northstar
  # Where a business takes payments. Square keeps one balance for each.
  value Place, id : String, name : String

  # A company's account at a service. Its news has been read from
  # `began_at`, when the company first connected it, until `synced_until`.
  value Connection, service : String, account_id : String, account_name : String, place_id : String?, places : Array(Place),
    sealed_keys : String?, status : ConnectionStatus, problem : String?, connected_by : String, connected_at : Time,
    began_at : Time, renew_at : Time?, worked_at : Time?, synced_until : Time?, revision : Int32 do
    def live? : Bool
      status.connected?
    end
  end
end
