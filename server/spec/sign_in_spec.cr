require "./spec_helper"
require "./support/office"

module Northstar::Specs
  Spec.before_each { sql("DELETE FROM attempts WHERE key LIKE 'address/%'") }

  describe "Signing in" do
    it "opens the books of one company, until signing out" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in("  #{office.email.upcase} ").should eq({204, nil})
      status, session = visitor.get("/v1/session")
      {status, session["person"]["name"], session["company"], session["sample"], session["twoStep"]}.should eq({200, "Ada Marsh", "Office", false, false})
      visitor.get("/v1/books").first.should eq(200)
      kept = visitor.cookie
      visitor.send("/v1/session", method: "DELETE").first.should eq(204)
      visitor.get("/v1/books", {"Cookie" => "northstar=#{kept}"}).first.should eq(401)
    end

    it "sets a cookie that scripts and other sites cannot use" do
      office = Office.new
      response = Visitor.new.client.post("/v1/session", json: {email: office.email, password: PASSWORD}, headers: {"X-Requested-With" => "northstar"})
      cookie = response.headers["Set-Cookie"]
      ["HttpOnly", "SameSite=Lax", "path=/"].each { |part| cookie.should contain(part) }
      ENV["CRYSTAL_ENV"] = "production"
      SessionCookie.name.should eq("__Host-northstar")
      response = HTTP::Server::Response.new(IO::Memory.new)
      SessionCookie.write(response, "x")
      response.cookies["__Host-northstar"].secure.should be_true
    ensure
      ENV["CRYSTAL_ENV"] = "test"
    end

    it "answers alike whether the email or the password is wrong" do
      office = Office.new
      Office.new(password: nil).tap { |invited| Visitor.new.sign_in(invited.email).should eq({401, "not_right"}) }
      answers = [office.email, "nobody@office.example"].map do |email|
        status, body = Visitor.new.send("/v1/session", {email: email, password: "not the password"})
        {status, body["error"].as_h.reject("request_id")}
      end
      answers.uniq.size.should eq(1)
      answers.first.first.should eq(401)
    end

    it "slows guessing down, for one email and for one address" do
      office = Office.new
      Sessions::CreateService::TRIES_PER_EMAIL.times { Visitor.new.sign_in(office.email, "not the password").first.should eq(401) }
      response = Visitor.new.client.post("/v1/session", json: {email: office.email, password: PASSWORD}, headers: {"X-Requested-With" => "northstar"})
      response.status_code.should eq(429)
      response.headers["Retry-After"].to_i.should be_close(900, 10)
      Specs.sql("UPDATE attempts SET resets_at = now() - interval '1 second'")
      Visitor.new.sign_in(office.email).first.should eq(204)
    end

    it "lets nobody keep somebody else out by guessing" do
      office = Office.new
      Sessions::CreateService::TRIES_PER_EMAIL.times { expect_raises(Refusal) { Sessions::CreateService.new.call(office.email, "not the password", nil, "stranger") } }
      expect_raises(Attempts::TooMany) { Sessions::CreateService.new.call(office.email, PASSWORD, nil, "stranger") }
      Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home").should_not be_empty
    end

    it "limits guessing from everywhere together" do
      office = Office.new
      Sessions::CreateService::TRIES_FROM_ANYWHERE.times { |i| expect_raises(Refusal) { Sessions::CreateService.new.call(office.email, "not the password", nil, "stranger-#{i}") } }
      expect_raises(Attempts::TooMany) { Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home") }
    end

    it "counts a larger IPv6 network too" do
      office = Office.new
      Sessions::CreateService::TRIES_PER_NETWORK.times { |i| expect_raises(Refusal) { Sessions::CreateService.new.call(office.email, "not the password", nil, "stranger-#{i}", "2001:db8:1::/48") } }
      expect_raises(Attempts::TooMany) { Sessions::CreateService.new.call(office.email, PASSWORD, nil, "stranger", "2001:db8:1::/48") }
      Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home", "2001:db8:2::/48").should_not be_empty
      from = ->(address : String) do
        request = HTTP::Request.new("POST", "/v1/session", HTTP::Headers{"X-Requested-With" => "northstar", "Content-Type" => "application/json"}, {email: office.email, password: "x"}.to_json)
        request.remote_address = Socket::IPAddress.new(address, 1)
        response = HTTP::Server::Response.new(IO::Memory.new)
        APP.router.process(HTTP::Server::Context.new(request, response))
        response.status_code
      end
      (0...Sessions::CreateService::TRIES_PER_NETWORK).map { |i| from.call("2001:db8:7:#{i.to_s(16)}::1") }.uniq!.should eq([401])
      from.call("2001:db8:7:ff::1").should eq(429)
      from.call("2001:db8:8::1").should eq(401)
    end

    it "lets somebody in from a browser they used before, however many guess elsewhere" do
      office, home = Office.new, Visitor.new
      home.sign_in(office.email).first.should eq(204)
      home.send("/v1/session", method: "DELETE").first.should eq(204)
      Sessions::CreateService::TRIES_FROM_ANYWHERE.times { |i| expect_raises(Refusal) { Sessions::CreateService.new.call(office.email, "not the password", nil, "stranger-#{i}") } }
      PasswordResets::CreateService::MAILS_FROM_ANYWHERE.times { |i| PasswordResets::CreateService.new.call(office.email, "stranger-#{i}") }
      Visitor.new.sign_in(office.email).first.should eq(429)
      home.send("/v1/password-resets", {email: office.email}).first.should eq(204)
      home.sign_in(office.email).first.should eq(204)
      # It is no way around the limit, and says nothing about anybody else.
      home.send("/v1/session", method: "DELETE").first.should eq(204)
      Sessions::CreateService::TRIES_PER_EMAIL.times { home.sign_in(office.email, "not the password").first.should eq(401) }
      home.sign_in(office.email).first.should eq(429)
      other = Office.new
      Sessions::CreateService::TRIES_FROM_ANYWHERE.times { |i| expect_raises(Refusal) { Sessions::CreateService.new.call(other.email, "not the password", nil, "stranger-#{i}") } }
      home.sign_in(other.email).first.should eq(429)
    end

    it "limits how often a password is confirmed, also with the right one" do
      office = Office.new
      member = office.member(Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home"))
      Passwords::Confirming::CONFIRMATIONS.times { expect_raises(Refusal) { Passwords::UpdateService.new.call(member, PASSWORD, "short") } }
      expect_raises(Attempts::TooMany) { Passwords::UpdateService.new.call(member, PASSWORD, "short") }
    end

    it "limits guesses of a code, wherever they come from" do
      office = Office.new
      member = office.member(Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home"))
      secret = OneTimeCodes.new_secret
      code = OneTimeCodes.code_for(OneTimeCodes.decode(secret), OneTimeCodes.step_at(Time.utc))
      TwoSteps::CreateService.new.call(member, PASSWORD, secret, code)
      Sessions::CreateService::TRIES_PER_EMAIL.times { |i| expect_raises(Refusal) { Sessions::CreateService.new.call(office.email, PASSWORD, "wrong", "stranger-#{i}") } }
      expect_raises(Attempts::TooMany) { Sessions::CreateService.new.call(office.email, PASSWORD, "wrong", "stranger") }
    end

    it "gives nothing for a password that is replaced while it is checked" do
      office = Office.new
      member = office.member(Sessions::CreateService.new.call(office.email, PASSWORD, nil, "home"))
      tries = [
        -> { Sessions::CreateService.new.call(office.email, PASSWORD, nil, "thief"); nil },
        -> { Passwords::UpdateService.new.call(member, PASSWORD, "what the thief wants") },
        -> { TwoSteps::DestroyService.new.call(member, PASSWORD, nil) },
      ]
      tries.each do |try|
        held, done = Channel(Nil).new, Channel(String).new
        old = Accounts.login(office.org_id, office.person_id).try(&.password_digest)
        spawn do
          DATABASE.transaction do
            DATABASE.with_connection(&.exec("UPDATE logins SET password_digest = $1 WHERE org_id = $2", Passwords.digest("a new long password"), office.org_id))
            held.send(nil)
            sleep 300.milliseconds
          end
        end
        held.receive
        spawn do
          try.call
          done.send("went through")
        rescue ex : Refusal
          done.send(ex.code)
        end
        done.receive.should eq("not_right")
        Specs.sql("UPDATE logins SET password_digest = $1 WHERE org_id = $2", old, office.org_id)
      end
    end

    it "counts an IPv6 network as one address" do
      Specs.sql("DELETE FROM attempts WHERE key LIKE 'address/%'")
      ["2001:db8:1:2::1", "2001:db8:1:2::ffff", "2001:db8:1:3::1"].each do |from|
        request = HTTP::Request.new("POST", "/v1/links/look", HTTP::Headers{"X-Requested-With" => "northstar", "Content-Type" => "application/json"}, {token: "x"}.to_json)
        request.remote_address = Socket::IPAddress.new(from, 1)
        context = HTTP::Server::Context.new(request, HTTP::Server::Response.new(IO::Memory.new))
        APP.router.process(context)
      end
      DATABASE.with_connection(&.query_all("SELECT count FROM attempts WHERE key LIKE 'address/%' ORDER BY count", as: Int32)).should eq([1, 2])
    end

    it "refuses changes another site causes" do
      office, visitor = Office.new, Visitor.new
      body = {email: office.email, password: PASSWORD}
      visitor.send("/v1/session", body, headers: {} of String => String).first.should eq(403)
      visitor.send("/v1/session", body, headers: {"X-Requested-With" => "northstar", "Origin" => "https://evil.example"}).first.should eq(403)
      visitor.sign_in(office.email).first.should eq(204)
      visitor.send("/v1/session", method: "DELETE", headers: {} of String => String).first.should eq(403)
      visitor.get("/v1/session").first.should eq(200)
    end

    it "acts for whoever signed in and nobody else, except in a sample" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      visitor.get("/v1/books", {"X-Northstar-Person" => office.person_id}).first.should eq(200)
      visitor.get("/v1/books", {"X-Northstar-Person" => "agent-bank"}).first.should eq(401)
      visitor.get("/v1/books", {"X-Northstar-Person" => "elena"}).first.should eq(401)
      Company.new.get("/v1/books", actor: "tom").status_code.should eq(200)
      Company.new.get("/v1/books", actor: "agent-bank").status_code.should eq(401)
    end

    it "lets a viewer read everything and change nothing" do
      office, visitor = Office.new, Visitor.new
      Specs.sql("UPDATE people SET access = 'VIEWER' WHERE org_id = $1 AND id = $2", office.org_id, office.person_id)
      visitor.sign_in(office.email)
      APP.router.registered_routes.reject(&.public?).each do |route|
        method, path = route.method.to_s.upcase, route.path.gsub(/:\w+/, "x")
        next if method.in?("HEAD", "OPTIONS") || path == "/v1/session"
        next if path.starts_with?("/v1/two-step") || path.in?("/v1/password", "/v1/me") # Their own account.
        status, _ = method == "GET" ? visitor.get(path) : visitor.send(path, method: method)
        # Opening balances, the bank file and who took out tax numbers are an owner's to see, and what is in a payment's file a bookkeeper's.
        kept = path.in?("/v1/opening", "/v1/bank-file", "/v1/vendor-tax-files", "/v1/payment-runs/x/file")
        {route.path, status == 403}.should eq({route.path, (method != "GET" || kept) && path != "/v1/search"})
      end
    end

    it "holds up nobody else while a password is checked" do
      Passwords.cost = 10
      turns = 0
      done = false
      spawn do
        until done
          turns += 1
          sleep 2.milliseconds
        end
      end
      Passwords.digest(PASSWORD)
      done = true
      turns.should be > 5
    ensure
      Passwords.cost = 4
    end

    it "ends for somebody who has left" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      Specs.sql("UPDATE people SET left_at = now() WHERE org_id = $1 AND id = $2", office.org_id, office.person_id)
      visitor.get("/v1/session").first.should eq(401)
      visitor.sign_in(office.email).should eq({401, "not_right"})
      visitor.send("/v1/links/look", {token: office.link}).first.should eq(410)
    end
  end

  describe Links do
    it "invites an owner by email, who chooses a password and is in" do
      Azu::Mail.clear_deliveries
      office = Office.new(password: nil)
      Accounts.send_link(office.org_id, office.person_id)
      item = DATABASE.with_connection(&.query_one("SELECT id, org_id, kind, key, input, attempts FROM job_outbox WHERE org_id = $1", office.org_id, as: WorkItem))
      item.input.to_json.should_not contain("token")
      Mailing.perform(item)
      mail = Azu::Mail.deliveries.last
      mail.subject.should eq("Join Office on Northstar")
      token = mail.text.to_s[/choose-password#(\S+)/, 1]

      visitor = Visitor.new
      visitor.send("/v1/links/look", {token: token})[1].should eq(JSON.parse({kind: "INVITATION", name: "Ada Marsh", email: office.email, company: "Office"}.to_json))
      visitor.send("/v1/links/use", {token: token, password: "short"})[0].should eq(422)
      visitor.send("/v1/links/use", {token: token, password: PASSWORD})[0].should eq(200)
      visitor.get("/v1/session").first.should eq(200)
      Visitor.new.send("/v1/links/use", {token: token, password: PASSWORD})[0].should eq(410)
    end

    it "keeps a printed link working when an invitation was still waiting to be sent" do
      Azu::Mail.clear_deliveries
      office = Office.new(password: nil)
      Accounts.send_link(office.org_id, office.person_id)
      Outbox.add(office.org_id, "mail", "other", {letter: "invoice", mailId: "m1"})
      printed = Links.print(office.org_id, office.person_id)
      ids = DATABASE.with_connection(&.query_all("SELECT id FROM job_outbox WHERE org_id = $1 AND key LIKE 'link-%'", office.org_id, as: Int64))
      ids.each { |id| Outbox.perform(id) { |item| Mailing.perform(item) } }
      Azu::Mail.deliveries.should be_empty
      Visitor.new.send("/v1/links/look", {token: printed}).first.should eq(200)
      DATABASE.with_connection(&.query_one("SELECT COUNT(*) FROM job_outbox WHERE org_id = $1 AND done_at IS NULL", office.org_id, as: Int64)).should eq(1)
    end

    it "resets a password once, ends every session, and expires" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      older, token = office.link, office.link
      Visitor.new.send("/v1/links/look", {token: older}).first.should eq(410)
      Visitor.new.send("/v1/links/use", {token: token, password: "another long password"}).first.should eq(200)
      visitor.get("/v1/session").first.should eq(401)
      visitor.sign_in(office.email).first.should eq(401)
      visitor.sign_in(office.email, "another long password").first.should eq(204)

      token = office.link
      Specs.sql("UPDATE links SET expires_at = now() - interval '1 second' WHERE org_id = $1", office.org_id)
      Visitor.new.send("/v1/links/use", {token: token, password: PASSWORD}).first.should eq(410)
    end

    it "answers alike whether somebody has an account, and writes only to who does" do
      office = Office.new
      count = -> { DATABASE.with_connection(&.query_one("SELECT COUNT(*) FROM job_outbox WHERE kind = 'mail' AND org_id = $1", office.org_id, as: Int64)) }
      Visitor.new.send("/v1/password-resets", {email: "nobody-#{office.email}"}).should eq({204, JSON.parse("{}")})
      count.call.should eq(0)
      Visitor.new.send("/v1/password-resets", {email: office.email}).should eq({204, JSON.parse("{}")})
      # Nobody waits for it: how long it takes would say that there is somebody.
      100.times { count.call == 1 ? break : sleep(20.milliseconds) }
      count.call.should eq(1)
    end

    it "answers before it looks whether there is such an account" do
      office = Office.new
      held, done = Channel(Nil).new, Channel(Nil).new
      spawn do
        DATABASE.transaction do
          Specs.sql("LOCK TABLE people IN ACCESS EXCLUSIVE MODE")
          held.send(nil)
          select
          when done.receive
          when timeout(3.seconds)
          end
        end
      end
      held.receive
      began = Time.instant
      Visitor.new.send("/v1/password-resets", {email: office.email}).first.should eq(204)
      (Time.instant - began).should be < 1.second
      done.send(nil)
    end

    it "takes a null character for what it is: not part of any address" do
      office = Office.new
      Visitor.new.sign_in("nobody\0@office.example").should eq({401, "not_right"})
      Visitor.new.send("/v1/password-resets", {email: "nobody\0@office.example"}).first.should eq(204)
      owner = Visitor.new.tap(&.sign_in(office.email))
      owner.command("/v1/people", {name: "T\0m", email: "a\0b@office.example", access: "VIEWER"}).first.should be < 500
      owner.command("/v1/customers", {id: "c-1", name: "Inn\0", termsDays: 14}).first.should be < 500
      owner.command("/v1/customers", {id: "c-\0", name: "Inn", termsDays: 14}).first.should be < 500
      owner.command("/v1/policy", {name: "\0"}, method: "PUT").first.should be < 500
      owner.command("/v1/invoices/i-1", {revision: 0, terms: {customerId: "c\0", issueDate: "2026-12-24", dueDate: "2026-12-24", taxBps: 0, items: [{description: "a\0", quantity: 1, unitPrice: 1}]}}, method: "PUT").first.should be < 500
      owner.command("/v1/proposals/a%00b/reject", {revision: 1, reason: "a\0b"}).first.should be < 500
      owner.command("/v1/documents", {name: "a\0.pdf", content: Base64.strict_encode("%PDF-\0")}).first.should be < 500
      owner.command("/v1/bank-lines/import", {name: "a\0.csv", content: "Date,Description,Amount\n2026-12-01,a\0b,1.00"}).first.should be < 500
      bill = {vendor: "Inn", number: "1", billDate: "2026-12-21", amount: 1, summary: "x", lines: [{description: "x", amount: 1}]}
      owner.command("/v1/documents", {name: "a", bill: bill.merge(account: "a\0")}).first.should eq(422)
      owner.command("/v1/documents", {name: "a", bill: bill.merge(account: "9999")}).first.should eq(422)
      owner.send("/v1/search", {q: "a\0"}).first.should be < 500
      %w[/v1/entries/a%00 /v1/entries?account=%00 /v1/bills?after=%00].each { |path| owner.get(path).first.should be < 500 }
    end

    it "lets one of two in who use a link at once" do
      office = Office.new
      token = office.link
      answers = Channel(Int32).new
      2.times { spawn { answers.send(Visitor.new.send("/v1/links/use", {token: token, password: PASSWORD}).first) } }
      [answers.receive, answers.receive].sort!.should eq([200, 410])
    end
  end

  describe "The second step" do
    it "matches the published examples" do
      key = "12345678901234567890".to_slice
      {59 => "287082", 1111111109 => "081804", 2000000000 => "279037"}.each do |time, code|
        OneTimeCodes.code_for(key, OneTimeCodes.step_at(Time.unix(time))).should eq(code)
      end
      OneTimeCodes.decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ").should eq(key)
    end

    it "asks for a code, and takes each once" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      other = Visitor.new.tap(&.sign_in(office.email))
      secret = OneTimeCodes.new_secret
      now = OneTimeCodes.step_at(Time.utc)
      code = ->(step : Int64) { OneTimeCodes.code_for(OneTimeCodes.decode(secret), step) }
      member = office.member(visitor.cookie)
      expect_raises(Refusal, /not right/) { TwoSteps::CreateService.new.call(member, "not the password", secret, code.call(now)) }
      expect_raises(Refusal, /clock/) { TwoSteps::CreateService.new.call(member, PASSWORD, secret, "000000") }
      recovery = TwoSteps::CreateService.new.call(member, PASSWORD, secret, code.call(now - 1))
      recovery.uniq.size.should eq(10)
      visitor.get("/v1/session")[1]["twoStep"].as_bool.should be_true
      other.get("/v1/session").first.should eq(401)

      fresh = Visitor.new
      fresh.sign_in(office.email).should eq({401, "code_required"})
      fresh.sign_in(office.email, code: "123456").should eq({401, "wrong_code"})
      fresh.sign_in(office.email, code: code.call(now - 1)).should eq({401, "wrong_code"})
      fresh.sign_in(office.email, code: code.call(now)).should eq({204, nil})
      fresh.sign_in(office.email, code: code.call(now)).should eq({401, "wrong_code"})
      fresh.sign_in(office.email, code: recovery.first.upcase).should eq({204, nil})
      fresh.sign_in(office.email, code: recovery.first).should eq({401, "wrong_code"})
    end

    it "is not skipped by a link, and its secret is unreadable in the database" do
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      secret = OneTimeCodes.new_secret
      TwoSteps::CreateService.new.call(office.member(visitor.cookie), PASSWORD, secret, OneTimeCodes.code_for(OneTimeCodes.decode(secret), OneTimeCodes.step_at(Time.utc)))
      Accounts.login(office.org_id, office.person_id).to_json.should_not contain(secret)
      stranger = Visitor.new
      stranger.send("/v1/links/use", {token: office.link, password: "another long password"}).first.should eq(200)
      stranger.get("/v1/session").first.should eq(401)
      stranger.sign_in(office.email, "another long password").should eq({401, "code_required"})
    end
  end

  describe Sealed do
    it "opens only what it sealed, for the same purpose, untouched" do
      sealed = Sealed.seal("a secret", "one")
      Sealed.open(sealed, "one").should eq("a secret")
      Sealed.seal("a secret", "one").should_not eq(sealed)
      expect_raises(Sealed::Broken) { Sealed.open(sealed, "two") }
      bytes = Base64.decode(sealed).tap { |raw| raw[20] ^= 1 }
      expect_raises(Sealed::Broken) { Sealed.open(Base64.strict_encode(bytes), "one") }
    end
  end

  describe Passwords do
    it "refuses what is easy to guess or would be cut off" do
      expect_raises(Refusal, /at least 12/) { Passwords.digest("elevenchars") }
      expect_raises(Refusal, /too long/) { Passwords.digest("x" * 73) }
      Passwords.right?("x" * 72 + "y", Passwords.digest("x" * 72)).should be_false
      Passwords.right?("", nil).should be_false
    end
  end
end
