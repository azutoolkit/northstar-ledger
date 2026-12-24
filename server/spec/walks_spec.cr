require "./spec_helper"

# The interface's own rules answered these requests first (`src/data/server-fixtures.test.ts`). The server must give
# the same answers, word for word, and end with the same books.
module Northstar::Specs
  WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/walks.json"))["walks"].as_a

  # What the walk changed, laid over what the company started with.
  private def self.expected(start : JSON::Any, changes : JSON::Any) : JSON::Any
    books = start.as_h.dup
    gone = changes["gone"]?.try(&.as_a) || [] of JSON::Any
    books["billPayments"] = JSON::Any.new(books["billPayments"].as_a.reject(&.["id"].in?(gone)))
    changes.as_h.each do |list, changed|
      next if list == "gone"
      next books[list] = changed unless changed.as_a?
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
      assessor, waiting = Assessor.new(books), books.waiting_items
      proposals = snapshot.proposals.map do |proposal|
        found = assessor.assess(proposal)
        json({id: proposal.id, tier: found.tier.value, confidence: found.confidence, approvalsRequired: found.approvals_required,
              secondPerson: found.second_person.try(&.to_s.downcase), doubts: found.doubts.map(&.to_s.underscore),
              stops: found.stops.map(&.to_s.downcase), passed: found.passed})
      end
      lines = snapshot.bank_lines.map do |line|
        exact = Matching.exact(line, waiting)
        exact ? json({id: line.id, exact: exact.id}) : json({id: line.id})
      end
      {proposals: proposals, bankLines: lines}
    end
  end

  LISTS = %w[journal bills proposals invoices bankLines cardBatches billPayments]

  # Which rows of each list were sent. That each is sent as it is, is compared with the whole books.
  private def self.ids_in(slice : JSON::Any, whole : Hash(String, JSON::Any)) : JSON::Any
    ids = LISTS.to_h do |list|
      rows = slice[list].as_a
      rows.each { |row| row.should eq whole["#{list}/#{row["id"]}"] }
      {list, rows.map(&.["id"])}
    end
    json(ids)
  end

  # Every page, a few opened documents and some searches, as the interface answered them from its own copy.
  private def self.compare_reading(company : Company, reading : JSON::Any) : Nil
    books = company.books
    whole = LISTS.flat_map { |list| books[list].as_a.map { |row| {"#{list}/#{row["id"]}", row} } }.to_h
    reading["pages"].as_a.each do |list|
      path = list["path"].as_s
      after = nil
      list["pages"].as_a.each do |page|
        address = after ? "#{path}#{path.includes?('?') ? '&' : '?'}#{URI::Params.encode({"after" => after})}" : path
        answer = JSON.parse(company.get(address).body)
        after = answer["next"]?.try(&.as_s)
        {address, ids_in(answer["rows"], whole), after}.should eq({address, page["rows"], page["next"]?.try(&.as_s)})
      end
      after.should be_nil
    end
    JSON.parse(company.get("/v1/activity").body).should eq reading["activity"]
    reading["totals"].as_a.each do |span|
      path = "/v1/totals?from=#{span["from"]}&to=#{span["to"]}"
      {path, JSON.parse(company.get(path).body)}.should eq({path, span})
    end
    reading["opened"].as_a.each do |one|
      path = one["path"].as_s
      {path, ids_in(JSON.parse(company.get(path).body), whole)}.should eq({path, one["rows"]})
    end
    reading["searches"].as_a.each do |search|
      text = search["text"].as_s
      {text, ids_in(JSON.parse(company.send("/v1/search", {q: text}).body), whole)}.should eq({text, search["rows"]})
    end
  end

  private def self.json(value) : JSON::Any
    JSON.parse(value.to_json)
  end

  describe "The interface and the server" do
    it "start with the same sample company" do
      Company.new.books.should eq JSON.parse(Samples::CreateService::BOOKS)
    end

    WALKS.each do |walk|
      it "agree on every step of walk #{walk["seed"]}", tags: ["walks", "part#{walk["seed"].as_i % 3}"] do
        company = Company.new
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
          part = json(LISTS.to_h { |list| {list, open_books[list].as_a.map(&.["id"])} })
          {where, part}.should eq({where, judged["part"]})
        end
        books = company.books
        expected(JSON.parse(Samples::CreateService::BOOKS), walk["changes"]).as_h.each do |list, items|
          {list, books[list]}.should eq({list, items})
        end
        compare_reading(company, walk["reading"])
        Books::CheckService.problems(company.org_id).should be_empty
      end
    end
  end
end
