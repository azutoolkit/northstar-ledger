require "./spec_helper"

# The interface's own rules answered these requests first (`src/data/server-fixtures.test.ts`). The server must give
# the same answers, word for word, and end with the same books.
module Northstar::Specs
  WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/walks.json"))["walks"].as_a

  # What the walk changed, laid over what the company started with.
  private def self.expected(start : JSON::Any, changes : JSON::Any) : JSON::Any
    books = start.as_h.dup
    changes.as_h.each do |list, changed|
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
    snapshot = SnapshotReader.read(org_id)
    Books.change(org_id) do |books|
      assessor, matching = Assessor.new(books), Matching.new(books)
      proposals = snapshot.proposals.map do |proposal|
        found = assessor.assess(proposal)
        json({id: proposal.id, tier: found.tier.value, confidence: found.confidence, approvalsRequired: found.approvals_required,
              stops: found.stops.map(&.to_s.downcase), passed: found.passed})
      end
      lines = snapshot.bank_lines.map do |line|
        next json({id: line.id}) unless found = matching.suggest(line)
        json({id: line.id, suggestion: {match: found.match, reason: found.reason, isExact: found.exact}})
      end
      {proposals: proposals, bankLines: lines}
    end
  end

  private def self.json(value) : JSON::Any
    JSON.parse(value.to_json)
  end

  describe "The interface and the server" do
    it "start with the same sample company" do
      Company.new.books.should eq JSON.parse(SampleCompany::BOOKS)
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
        end
        books = company.books
        expected(JSON.parse(SampleCompany::BOOKS), walk["changes"]).as_h.each do |list, items|
          {list, books[list]}.should eq({list, items})
        end
        LedgerCheck.problems(company.org_id).should be_empty
      end
    end
  end
end
