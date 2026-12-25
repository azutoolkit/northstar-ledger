module Northstar
  # Where a business takes payments, or one of its bank accounts. Square keeps one balance for each.
  value Place, id : String, name : String

  # A company's account at a service. Its news has been read from
  # `began_at`, when the company first connected it, until `synced_until`. A bank is read from the day `reads_from` on, its
  # `cursor` says how far, and its `balance` is what it said it holds. Until `synced_until` is set, a bank has not told all of its past.
  value Connection, service : String, account_id : String, account_name : String, place_id : String?, places : Array(Place),
    sealed_keys : String?, status : ConnectionStatus, problem : String?, connected_by : String, connected_at : Time,
    began_at : Time, renew_at : Time?, worked_at : Time?, synced_until : Time?, reads_from : Day? = nil, cursor : String? = nil,
    balance : Cents? = nil, revision : Int32 do
    def live? : Bool
      status.connected?
    end

    def bank? : Bool
      BankService::NAMES.has_key?(service)
    end

    def accounting? : Bool
      AccountingService::NAMES.has_key?(service)
    end
  end
end
