require "./spec_helper"

# The interface's own rules answered these requests first (`src/data/server-fixtures.test.ts`). The server must give
# the same answers, word for word, and end with the same books.
module Northstar::Specs
  WALKS = JSON.parse(File.read("#{__DIR__}/fixtures/walks.json"))["walks"].as_a

  # What the walk changed, laid over what the company started with.
  private def self.expected(start : JSON::Any, changes : JSON::Any) : JSON::Any
    books = start.as_h.dup
    changes.as_h.each do |list, changed|
      items = books[list].as_a.dup
      changed.as_a.each do |item|
        index = items.index { |other| other["id"] == item["id"] }
        index ? (items[index] = item) : (items << item)
      end
      books[list] = JSON::Any.new(items)
    end
    JSON::Any.new(books)
  end

  describe "The interface and the server" do
    it "start with the same sample company" do
      Company.new.books.should eq JSON.parse(SampleCompany::BOOKS)
    end

    WALKS.each do |walk|
      it "agree on every step of walk #{walk["seed"]}" do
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
