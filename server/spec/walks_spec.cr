require "./spec_helper"

# The interface's own rules answered these requests first (`src/data/server-fixtures.test.ts`). The server must give
# the same answers, word for word, and end with the same books.
module Northstar::Specs
  WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/walks.json"))["walks"].as_a
  # The same, by a company whose customers pay online. It starts from books of its own.
  SERVICE_WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/service-walks.json"))

  # The same, by a company whose bank took lines back.
  BANK_WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/bank-walks.json"))

  # The same, by a company that pays its vendors.
  PAYMENT_WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/payment-walks.json"))

  # What the walk changed, laid over what the company started with.
  private def self.expected(start : JSON::Any, changes : JSON::Any) : JSON::Any
    books = start.as_h.dup
    gone = changes["gone"]?.try(&.as_a) || [] of JSON::Any
    books["billPayments"] = JSON::Any.new(books["billPayments"].as_a.reject(&.["id"].in?(gone)))
    changes.as_h.each do |list, changed|
      next if list == "gone"
      # Accounts have a number instead of an id, and are always sent whole.
      next books[list] = changed if changed.as_a?.nil? || list == "accounts"
      items = books[list].as_a.dup
      changed.as_a.each do |item|
        index = items.index { |other| other["id"] == item["id"] }
        index ? (items[index] = item) : (items << item)
      end
      books[list] = JSON::Any.new(items)
    end
    JSON::Any.new(books)
  end

  private def self.judgements(org_id : Int64) : NamedTuple(proposals: Array(JSON::Any), bankLines: Array(JSON::Any))
    snapshot = Books::SnapshotReader.read_all(org_id)
    Books.change(org_id) do |books|
      assessor, waiting, payouts = Assessor.new(books), books.waiting_items, books.waiting_payouts
      proposals = snapshot.proposals.map do |proposal|
        found = assessor.assess(proposal)
        json({id: proposal.id, tier: found.tier.value, confidence: found.confidence, approvalsRequired: found.approvals_required,
              secondPerson: found.second_person.try(&.to_s.downcase), doubts: found.doubts.map(&.to_s.underscore),
              stops: found.stops.map(&.to_s.underscore), passed: found.passed})
      end
      lines = snapshot.bank_lines.map do |line|
        exact = Matching.exact(line, waiting, payouts, books)
        case exact
        in Array  then json({id: line.id, exact: exact.first.id})
        in Payout then json({id: line.id, exact: exact.id})
        in Nil    then json({id: line.id})
        end
      end
      {proposals: proposals, bankLines: lines}
    end
  end

  LISTS  = %w[journal bills proposals invoices bankLines cardBatches billPayments vendorCredits deposits depositRequests]
  ONLINE = LISTS + %w[payouts movements]
  PAYING = LISTS + %w[sweeps]

  # Which rows of each list were sent. That each is sent as it is, is compared with the whole books.
  private def self.ids_in(slice : JSON::Any, whole : Hash(String, JSON::Any), lists : Array(String)) : JSON::Any
    ids = lists.to_h do |list|
      rows = slice[list].as_a
      rows.each { |row| row.should eq whole["#{list}/#{row["id"]}"] }
      {list, rows.map(&.["id"])}
    end
    json(ids)
  end

  # Every page, a few opened documents and some searches, as the interface answered them from its own copy.
  private def self.compare_reading(company : Company, reading : JSON::Any, lists : Array(String)) : Nil
    books = company.books
    whole = lists.flat_map { |list| books[list].as_a.map { |row| {"#{list}/#{row["id"]}", row} } }.to_h
    reading["pages"].as_a.each do |list|
      path = list["path"].as_s
      after = nil
      list["pages"].as_a.each do |page|
        address = after ? "#{path}#{path.includes?('?') ? '&' : '?'}#{URI::Params.encode({"after" => after})}" : path
        answer = JSON.parse(company.get(address).body)
        after = answer["next"]?.try(&.as_s)
        {address, ids_in(answer["rows"], whole, lists), after}.should eq({address, page["rows"], page["next"]?.try(&.as_s)})
      end
      after.should be_nil
    end
    JSON.parse(company.get("/v1/activity").body).should eq reading["activity"]
    reading["totals"].as_a.each do |span|
      path = "/v1/totals?from=#{span["from"]}&to=#{span["to"]}"
      {path, JSON.parse(company.get(path).body)}.should eq({path, span})
    end
    reading["aging"].as_a.each do |aging|
      path = "/v1/aging?side=#{aging["side"]}&on=#{aging["on"]}"
      answer = JSON.parse(company.get(path).body)
      # The server knows about matches that were undone, so nothing is ever left over here.
      {path, answer["documents"].as_a.sum(&.["left"].as_i64)}.should eq({path, answer["balance"]})
      {path, answer["balance"], aging["documents"]? && answer["documents"]}.should eq({path, aging["balance"], aging["documents"]?})
    end
    reading["statements"].as_a.each do |statement|
      path = "/v1/customers/#{statement["customerId"]}/statement?from=#{statement["from"]}&to=#{statement["to"]}"
      {path, JSON.parse(company.get(path).body)}.should eq({path, statement})
    end
    reading["vendorTotals"].as_a.each do |totals|
      path = "/v1/vendor-totals?year=#{totals["year"]}"
      {path, JSON.parse(company.get(path).body)}.should eq({path, totals})
    end
    reading["vendorPayments"].as_a.each do |list|
      path = "/v1/vendors/#{list["vendorId"]}/payments?year=2026"
      {path, JSON.parse(company.get(path).body)}.should eq({path, list})
    end
    reading["opened"].as_a.each do |one|
      path = one["path"].as_s
      {path, ids_in(JSON.parse(company.get(path).body), whole, lists)}.should eq({path, one["rows"]})
    end
    reading["searches"].as_a.each do |search|
      text = search["text"].as_s
      {text, ids_in(JSON.parse(company.send("/v1/search", {q: text}).body), whole, lists)}.should eq({text, search["rows"]})
    end
  end

  private def self.json(value) : JSON::Any
    JSON.parse(value.to_json)
  end

  # Every step of a walk, and the books it ends with.
  private def self.follow(company : Company, start : JSON::Any, walk : JSON::Any, lists : Array(String)) : Nil
    walk["steps"].as_a.each_with_index do |step, index|
      response = company.send(step["path"].as_s, step["body"], actor: step["actor"].as_s, method: step["method"].as_s)
      answer = JSON.parse(response.body)
      where = "step #{index}: #{step["type"]} #{step["path"]} #{step["body"].to_json}"
      if refusal = step["error"]?
        fail "#{where}\nexpected a refusal, got #{response.body}" unless answer["error"]?
        {where, answer["error"]["code"], answer["error"]["message"]}.should eq({where, refusal["code"], refusal["message"]})
      else
        {where, answer}.should eq({where, step["outcome"]})
      end
      next unless judged = step["judged"]?
      here = judgements(company.org_id)
      {where, here[:proposals]}.should eq({where, judged["proposals"].as_a})
      {where, here[:bankLines]}.should eq({where, judged["bankLines"].as_a})
      open_books = company.open_books
      part = json(lists.to_h { |list| {list, open_books[list].as_a.map(&.["id"])} })
      {where, part}.should eq({where, judged["part"]})
    end
    books = company.books
    expected(start, walk["changes"]).as_h.each do |list, items|
      {list, books[list]}.should eq({list, items})
    end
    compare_reading(company, walk["reading"], lists)
    Books::CheckService.problems(company.org_id).should be_empty
  end

  describe "The interface and the server" do
    it "start with the same sample company" do
      Company.new.books.should eq JSON.parse(Samples::CreateService::BOOKS)
    end

    WALKS.each do |walk|
      it "agree on every step of walk #{walk["seed"]}", tags: ["walks", "part#{walk["seed"].as_i % 3}"] do
        follow(Company.new, JSON.parse(Samples::CreateService::BOOKS), walk, LISTS)
      end
    end

    SERVICE_WALKS["walks"].as_a.each do |walk|
      it "agree on every step of walk #{walk["seed"]} of a company that is paid online", tags: ["walks", "part#{walk["seed"].as_i % 3}"] do
        start = SERVICE_WALKS["start"]
        company = Company.new(Snapshot.from_json(start.to_json))
        company.books.should eq start
        follow(company, start, walk, ONLINE)
      end
    end

    BANK_WALKS["walks"].as_a.each do |walk|
      it "agree on every step of walk #{walk["seed"]} of a company whose bank took lines back", tags: ["walks", "part#{walk["seed"].as_i % 3}"] do
        start = BANK_WALKS["start"]
        company = Company.new(Snapshot.from_json(start.to_json))
        company.books.should eq start
        follow(company, start, walk, LISTS)
      end
    end

    PAYMENT_WALKS["walks"].as_a.each do |walk|
      it "agree on every step of walk #{walk["seed"]} of a company that pays its vendors", tags: ["walks", "part#{walk["seed"].as_i % 3}"] do
        start = PAYMENT_WALKS["start"]
        company = Company.new(Snapshot.from_json(start.to_json))
        paying_through_plaid(company.org_id) do
          company.books.should eq start
          follow(company, start, walk, PAYING)
        end
      end
    end
  end
end
