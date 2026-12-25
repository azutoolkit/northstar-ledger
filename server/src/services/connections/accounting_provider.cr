require "./provider"

module Northstar
  # What Northstar needs from software that takes our entries.
  abstract class Connections::AccountingProvider < Connections::Provider
    # It took the request and said no. The message is its own reason.
    class Refused < Exception
    end

    # The most of a reason anybody reads.
    REASON = 500

    # Its accounts, with those our entries cannot go to and why.
    abstract def accounts : Array(OutsideAccount)

    # Whether Northstar may make accounts there.
    abstract def creates? : Bool

    # Makes one that takes what is in ours.
    abstract def create(account : Northstar::Account) : Nil

    # The entry there that carries this mark, or nil.
    abstract def find(mark : ExportMark) : String?

    # Sends an entry, and answers its name there. `accounts` says where each of ours goes.
    abstract def send(entry : JournalEntry, accounts : Hash(String, String), mark : ExportMark) : String

    # How an account that Northstar makes is called.
    def self.name(account : Northstar::Account) : String
      "#{account.name} (Northstar)"
    end

    # Whatever a service says, in one line.
    private def refuse(reason : String?) : NoReturn
      raise Refused.new(CsvText.plain(reason || "", REASON).presence || "It gave no reason.")
    end

    private def dollars(cents : Cents) : Float64
      cents / 100
    end
  end
end
