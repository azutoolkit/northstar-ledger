require "./bank"
require "./client"

module Northstar
  # Mercury, through a token somebody at the company makes there. It only has to read.
  class Connections::Mercury < Connections::Bank
    URL     = "https://api.mercury.com"
    SANDBOX = "https://api-sandbox.mercury.com"
    # Mercury lists what began in some days, and a payment may settle, or come back, weeks after it began.
    LOOK_BACK  = 90.days
    PAGE       = 1_000
    MOST_PAGES =   100
    KINDS      = %w[checking savings]
    UNSETTLED  = "pending"

    record Keys, token : String do
      include JSON::Serializable
    end

    def initialize(@keys : Keys, @place_id : String?)
      @client = Client.new("Mercury", URI.parse(Connections.stand_in("mercury") || (Connections.sandbox? ? SANDBOX : URL)))
    end

    def account : Account
      company = ask("/organization")["organization"]
      places = accounts.map { |one| Place.new(id: one["id"].as_s, name: named(one)) }
      raise Locked.new("This Mercury account has no checking or savings account that is open.") if places.empty?
      Account.new(company["id"].as_s, company["legalBusinessName"].as_s, places)
    rescue KeyError | TypeCastError
      raise Silent.new("Mercury's answer about the account made no sense")
    end

    def read(from : Day, cursor : String?) : Reading
      today = Dates.of(Azu::Clock.now)
      since = {from, cursor.try { |day| Dates::WIRE.parse(day) } || from}.max - LOOK_BACK
      lines, gone = [] of BankNews::Line, [] of String
      transactions(since).each do |one|
        settled = one["postedAt"]?.try(&.as_s?).presence
        case one["status"].as_s
        when "sent"    then lines << line(one, settled) if settled
        when UNSETTLED then next
        else                gone << one["id"].as_s
        end
      end
      balance = accounts.find { |one| one["id"].as_s == @place_id }.try { |one| Bank.cents(one["currentBalance"]) }
      raise Locked.new("This account at Mercury is closed, or the token may not see it any more.") unless balance
      Reading.new(BankNews.new(lines, gone), Dates::WIRE.format(today), balance)
    rescue KeyError | TypeCastError | Time::Format::Error
      raise Silent.new("Mercury's list of transactions made no sense")
    end

    # Only somebody at the company can delete a token.
    def revoke : Bool
      false
    end

    private def line(one : JSON::Any, settled : String) : BankNews::Line
      on = Dates.of(Time::Format::ISO_8601_DATE_TIME.parse(settled))
      BankNews::Line.new(one["id"].as_s, on, Bank.cents(one["amount"]), Bank.words(one["bankDescription"]?.try(&.as_s?), one["counterpartyName"]?.try(&.as_s?)))
    end

    # The oldest first: what begins meanwhile comes last, and moves nothing to a page that was read already.
    private def transactions(since : Day) : Array(JSON::Any)
      found, read = {} of String => JSON::Any, 0
      MOST_PAGES.times do
        query = URI::Params.encode({"limit" => PAGE.to_s, "offset" => read.to_s, "start" => Dates::WIRE.format(since), "order" => "asc"})
        answer = ask("/account/#{segment(@place_id.to_s)}/transactions?#{query}")
        list = answer["transactions"].as_a
        list.each { |one| found[one["id"].as_s] = one }
        read += list.size
        return found.values if list.empty? || read >= answer["total"].as_i
      end
      raise Silent.new("Mercury did not come to an end")
    end

    private def accounts : Array(JSON::Any)
      found, after = [] of JSON::Any, nil
      MOST_PAGES.times do
        answer = ask("/accounts?#{URI::Params.encode({"limit" => PAGE.to_s, "start_after" => after}.compact)}")
        found.concat(answer["accounts"].as_a)
        after = answer.dig?("page", "nextPage").try(&.as_s?) || return found.select { |one| usable?(one) }
      end
      raise Silent.new("Mercury did not come to an end")
    end

    private def usable?(account : JSON::Any) : Bool
      account["status"].as_s == "active" && account["type"].as_s == "mercury" && account["kind"].as_s.downcase.in?(KINDS)
    end

    private def named(account : JSON::Any) : String
      name = account["nickname"]?.try(&.as_s?).presence || account["name"].as_s
      number = account["accountNumber"]?.try(&.as_s?).to_s
      number.size > 4 && !name.includes?(number[-4..]) ? "#{name}, ending in #{number[-4..]}" : name
    end

    private def ask(path : String) : JSON::Any
      answer = @client.ask("GET", "/api/v1#{path}", HTTP::Headers{"Authorization" => "Bearer #{@keys.token}"})
      return answer.body if answer.ok?
      raise Locked.new("Mercury does not accept this token. Make a new one there, and connect it again.") if answer.status.in?(401, 403)
      raise Locked.new("Mercury does not know this account any more. Connect it again.") if answer.status == 404
      raise Silent.new("Mercury answered #{answer.status}: #{answer.problem}")
    end
  end
end
