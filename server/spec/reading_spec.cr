require "./support/office"

module Northstar::Specs
  describe "Reading history" do
    it "neither skips nor repeats a row while entries are being posted" do
      company = Company.new
      first = JSON.parse(company.get("/v1/entries").body)
      company.send("/v1/proposals/p-meridian/approve", {revision: 1}).status_code.should eq 200
      seen = [] of String
      page = first
      while after = page["next"]?
        from = Place.parse(after.as_s)
        page = JSON.parse(company.get("/v1/entries?#{URI::Params.encode({"after" => after.as_s})}").body)
        page["rows"]["journal"].as_a.each do |entry|
          place = {entry["postingDate"].as_s, entry["number"].as_i64}
          seen << entry["id"].as_s if place < {from.on, from.number} && (upto = page["next"]?.try { |text| Place.parse(text.as_s) }; upto.nil? || place >= {upto.on, upto.number})
        end
      end
      seen.should eq seen.uniq
      seen.size.should eq company.books["journal"].as_a.size - 1 - History::PAGE_SIZE
    end

    it "adds up six months, with an entry in the month of its posting date" do
      company = Company.new
      activity = -> { JSON.parse(company.get("/v1/activity", actor: "elena").body).as_a }
      before = activity.call
      before.map(&.["start"].as_s).should eq %w[2026-07-01 2026-08-01 2026-09-01 2026-10-01 2026-11-01 2026-12-01]
      before.first["net"].as_h.should be_empty
      company.send("/v1/proposals/p-meridian/approve", {revision: 1}).status_code.should eq 200
      after = activity.call
      after[...-1].should eq before[...-1]
      (after.last["net"]["5080"].as_i64 - (before.last["net"]["5080"]?.try(&.as_i64) || 0)).should eq 128_450
      after.flat_map(&.["net"].as_h.keys).uniq!.all?(&.in?(Chart::RESULT)).should be_true
    end

    it "refuses places, accounts and filters that do not exist" do
      company = Company.new
      ["after=", "after=x", "after=2026-12-01", "after=2026-13-01~1~x", "after=2026-12-01~-1~x", "after=2026-12-01~1~%00", "account=9999", "account=%00"].each do |query|
        {query, company.get("/v1/entries?#{query}").status_code}.should eq({query, 422})
      end
      company.get("/v1/bills?show=some").status_code.should eq 422
    end

    it "answers 404 for what is not there, and nothing for a search that cannot match" do
      company = Company.new
      %w[entries bills invoices bank-lines proposals].each { |list| {list, company.get("/v1/#{list}/nothing").status_code}.should eq({list, 404}) }
      ["", "a", "\0\0", "x" * 5000].each do |text|
        answer = JSON.parse(company.send("/v1/search", {q: text}).body)
        LISTS.all? { |list| answer[list].as_a.empty? }.should be_true
      end
    end

    it "is closed to strangers, and shows a company nothing of another one" do
      paths = %w[/v1/entries /v1/bills /v1/invoices /v1/bank-lines /v1/entries/je-1 /v1/proposals/p-meridian /v1/books /v1/activity]
      paths.each { |path| {path, Visitor.new.get(path).first}.should eq({path, 401}) }
      Visitor.new.send("/v1/search", {q: "meridian"}).first.should eq 401

      Company.new
      office, visitor = Office.new, Visitor.new
      visitor.sign_in(office.email)
      visitor.get("/v1/entries/je-1").first.should eq 404
      visitor.get("/v1/proposals/p-meridian").first.should eq 404
      visitor.get("/v1/activity")[1].as_a.all?(&.["net"].as_h.empty?).should be_true
      visitor.get("/v1/entries")[1]["rows"]["journal"].as_a.should be_empty
      visitor.send("/v1/search", {q: "meridian"})[1]["proposals"].as_a.should be_empty
    end

    it "notices a kept total that is wrong" do
      company = Company.new
      Specs.sql("UPDATE account_balances SET balance_cents = balance_cents + 1 WHERE org_id = $1 AND account = '5100'", company.org_id)
      Specs.sql("UPDATE organizations SET bank_balance_cents = bank_balance_cents + 1 WHERE id = $1", company.org_id)
      LedgerCheck.problems(company.org_id).count(&.includes?("kept")).should eq 2
    end
  end
end
