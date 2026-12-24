require "./provider"

module Northstar
  # What Northstar needs from a service that tells what happened in a bank account. Its places are the accounts.
  abstract class Connections::Bank < Connections::Provider
    # `cursor` says how far it was read, in words of the service's own, if it was at all. `balance` is what the bank says the account holds
    # now, if it says so. One that is not `complete` has more to come soon.
    record Reading, news : BankNews, cursor : String?, balance : Cents?, complete : Bool = true

    # What is new since `cursor`, or since the day `from` where there is none. It may tell again what it told before, and
    # a little more than was asked for.
    abstract def read(from : Day, cursor : String?) : Reading

    # Banks write amounts as decimal numbers, in dollars. Anything else is not guessed at.
    def self.cents(amount : JSON::Any) : Cents
      found = (amount.as_i64? || amount.as_f).to_f * 100
      cents = found.round
      raise Provider::Silent.new("A bank sent an amount that is none") if (found - cents).abs > 0.01 || cents.abs > 1e14
      cents.to_i64
    end

    # The words of a bank, with the name of whoever paid or was paid if they do not say it.
    def self.words(text : String?, party : String?) : String
      text, party = CsvText.plain(text || "", BankLines::Statement::MAX_TEXT), CsvText.plain(party || "", 100)
      return text.presence || party.presence || "No description" if text.empty? || text.downcase.includes?(party.downcase)
      CsvText.plain("#{party}, #{text}", BankLines::Statement::MAX_TEXT)
    end
  end
end
