require "./fake_ledger"

module Northstar::Specs
  class FakeNetSuite < FakeLedger
    CLIENT_ID      = "client-id-of-the-integration"
    CERTIFICATE_ID = "certificate-id"

    # What somebody uploaded. Its public half checks every signature, with the `openssl` of this machine.
    property certificate : String?
    # Subsidiaries: id, name and currency. None is a NetSuite without them.
    getter subsidiaries = [] of {String, String, String}

    def begin : Nil
      super
      @subsidiaries.clear
      @certificate = nil
    end

    def service : String
      "netsuite"
    end

    def standard : Array(Kept)
      [
        Kept.new("1", "Checking", "Bank", "1000"), Kept.new("6", "Accounts Receivable", "AcctRec", "1100"), Kept.new("7", "Accounts Payable", "AcctPay", "2000"),
        Kept.new("54", "Sales", "Income", "4000"), Kept.new("60", "Expenses", "Expense", "6000"), Kept.new("61", "Expenses : Rent", "Expense", "6100"), Kept.new("90", "Headcount", "Stat", "9000"),
      ] + Chart::ACCOUNTS.map { |ours| Kept.new("9#{ours.code}", "#{ours.name} (Northstar)", KINDS[ours.category], "NS#{ours.code}") }
    end

    KINDS = {"Asset" => "OthCurrAsset", "Liability" => "OthCurrLiab", "Equity" => "Equity", "Revenue" => "Income", "Expense" => "Expense"}

    def address : String
      "https://#{company}-sb1.suitetalk.api.netsuite.com"
    end

    def answer(asked : Asked) : {Int32, JSON::Any}
      return token(asked) if asked.path.ends_with?("/oauth2/v1/token")
      return say(401, problem("Invalid login attempt.", "INVALID_LOGIN")) if @access.empty? || bearer(asked) != @access
      if @busy > 0
        @busy -= 1
        headers["Retry-After"] = "90"
        return say(429, problem("Concurrency limit", "CONCURRENCY_LIMIT_EXCEEDED"))
      end
      case asked.path
      when "/services/rest/query/v1/suiteql"       then rows(asked)
      when "/services/rest/record/v1/journalEntry" then journal_entry(asked.json)
      when %r{/journalEntry/eid:([A-Za-z0-9_-]+)\z}
        found = journal.find(&.mark.==($1))
        found ? say(200, {id: found.id, externalId: found.mark}) : say(404, problem("The record instance does not exist.", "NONEXISTENT_ID"))
      else say(404, problem("No such path", "NOT_FOUND"))
      end
    end

    private def token(asked : Asked) : {Int32, JSON::Any}
      form = URI::Params.parse(asked.body)
      head, claims, signature = form["client_assertion"].split('.')
      said = [head, claims].map { |part| JSON.parse(Base64.decode_string(part)) }
      right = said[0]["kid"] == CERTIFICATE_ID && said[0]["alg"] == "ES256" && said[1]["iss"] == CLIENT_ID && said[1]["scope"] == "rest_webservices" &&
              said[1]["aud"] == "#{address}/services/rest/auth/oauth2/v1/token" && (0..3600).includes?(said[1]["exp"].as_i64 - said[1]["iat"].as_i64)
      return say(400, {error: "invalid_client"}) unless right && confirms?(@certificate, "#{head}.#{claims}", Base64.decode(signature))
      @access = new_access
      say(200, {access_token: @access, expires_in: "3600", token_type: "bearer"})
    end

    def confirms?(certificate : String?, text : String, signature : Bytes) : Bool
      return false unless signature.size == 64 && certificate
      folder = File.tempname("northstar-spec")
      Dir.mkdir(folder)
      File.write("#{folder}/certificate.pem", certificate)
      File.write("#{folder}/text", text)
      File.write("#{folder}/signature", der(signature))
      File.write("#{folder}/key.pem", output("openssl", ["x509", "-in", "#{folder}/certificate.pem", "-pubkey", "-noout"]))
      output("openssl", ["dgst", "-sha256", "-verify", "#{folder}/key.pem", "-signature", "#{folder}/signature", "#{folder}/text"]).includes?("Verified OK")
    ensure
      FileUtils.rm_rf(folder) if folder
    end

    private def output(command : String, arguments : Array(String)) : String
      String.build { |text| Process.run(command, arguments, output: text) }
    end

    # The form `openssl` reads: two integers, without zeros in front and never negative.
    private def der(signature : Bytes) : Bytes
      numbers = [signature[0, 32], signature[32, 32]].map do |number|
        plain = number.to_a.skip_while(&.zero?)
        plain.unshift(0_u8) if plain.first >= 0x80
        [2_u8, plain.size.to_u8] + plain
      end
      all = numbers.flatten
      ::Slice.new(all.size + 2) { |index| index == 0 ? 0x30_u8 : index == 1 ? all.size.to_u8 : all[index - 2] }
    end

    private def rows(asked : Asked) : {Int32, JSON::Any}
      raise "SuiteQL needs this header" unless asked.headers["Prefer"]? == "transient"
      case asked.json["q"].as_s
      when /FROM subsidiary/
        return say(400, problem("Record 'subsidiary' was not found.", "INVALID_PARAMETER")) if subsidiaries.empty?
        items = subsidiaries.map { |id, name, symbol| {"id" => id, "name" => name, "symbol" => symbol} }
      when /FROM currency/ then items = [{"symbol" => currency}]
      else                      items = accounts.map { |one| {"id" => one.id, "acctnumber" => one.code, "fullname" => one.name, "accttype" => one.kind, "issummary" => one.id == "60" ? "T" : "F"} }
      end
      say(200, {items: items, hasMore: false, count: items.size})
    end

    private def journal_entry(sent : JSON::Any) : {Int32, JSON::Any}
      return say(400, problem("Please enter value(s) for: Subsidiary", "USER_ERROR")) if sent["subsidiary"]?.nil? != subsidiaries.empty?
      return say(400, problem("This record already exists", "DUP_RCRD")) if journal.any?(&.mark.==(sent["externalId"]))
      lines = sent["line"]["items"].as_a.map { |line| {line["account"]["id"].as_s, line["debit"]?.try { |amount| cents(amount) } || -cents(line["credit"])} }
      case booked = book(sent["externalId"].as_s, sent["tranDate"].as_s, lines, sent["memo"].as_s.split(' ').first)
      in FakeLedger::Booked
        headers["Location"] = "#{address}/services/rest/record/v1/journalEntry/#{booked.id}"
        say(204, nil)
      in String then say(400, problem(booked, "USER_ERROR"))
      in Nil    then say(503, {} of String => String)
      end
    end

    private def problem(detail : String, code : String)
      {type: "https://www.w3.org/Protocols/rfc2616/rfc2616-sec10.html#sec10.4.1", title: "Bad Request", status: 400, "o:errorDetails": [{detail: detail, "o:errorCode": code}]}
    end
  end
end
