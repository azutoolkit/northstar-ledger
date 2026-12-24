require "./spec_helper"

module Northstar::Specs
  private def self.lines(text : String)
    BankLines::Statement.read(text).map { |line| {line.on.to_s("%F"), line.amount, line.description} }
  end

  private def self.import(company : Company, text : String) : Azu::Testing::Response
    company.send("/v1/bank-lines/import", {name: "december.csv", content: text})
  end

  describe BankLines::Statement do
    it "finds its columns whatever the bank calls them" do
      wanted = [{"2026-12-01", -1250_i64, "COFFEE"}, {"2026-12-02", 123_456_i64, "PAYMENT"}]
      lines("Date,Description,Amount\n2026-12-01,COFFEE,-12.50\n2026-12-02,PAYMENT,1234.56\n").should eq(wanted)
      lines("Posting Date,Details,Debit,Credit,Balance\r\n12/02/2026,PAYMENT,,\"$1,234.56\",5\r\n12/1/26,COFFEE,12.5,,1\r\n").should eq(wanted)
      lines("\uFEFFAccount;0042\n\nBooking date;Payee;Amount\n2026-12-01T09:00;COFFEE;(12.50)\n2026-12-02;PAYMENT;\"1,234.56\"\n").should eq(wanted)
      lines("Date,Description,Type,Amount\n2026-12-01,COFFEE,Debit,12.50\n2026-12-02,PAYMENT,Credit,1234.56\n").should eq(wanted)
      # Signs in the amounts win: a refund on a debit card is money in.
      lines("Date,Description,Type,Amount\n2026-12-01,COFFEE,DEBIT_CARD,-12.50\n2026-12-02,PAYMENT,DEBIT_CARD,1234.56\n").should eq(wanted)
      lines("Date\tMemo\tMoney out\tMoney in\n2026-12-01\tCOFFEE\t-12.50\t\n2026-12-02\t PAY\u200BMENT \t0.00\t1234.56\n").last[2].should eq("PAY MENT")
    end

    it "refuses the whole file for one row it cannot read, and names the row" do
      head = "Date,Description,Amount,Currency\n2026-12-01,FINE,1.00,USD\n"
      {
        "2026-13-01,X,1.00,"     => "The date in row 3 could not be read.",
        "31/12/2026,X,1.00,"     => "The date in row 3 could not be read.",
        "2026-12-02,X,1.234,"    => "The amount in row 3 could not be read.",
        "2026-12-02,X,\"1,23\"," => "The amount in row 3 could not be read.",
        "2026-12-02,X,,"         => "The amount in row 3 could not be read.",
        "2026-12-02"             => "The amount in row 3 could not be read.",
        "2026-12-02,X,1.00,EUR"  => "Row 3 is in EUR. Only US dollars can be booked.",
      }.each do |row, problem|
        expect_raises(Refusal, problem) { BankLines::Statement.read(head + row) }
      end
    end

    it "refuses what is no statement" do
      ["", "hello", "Date,Amount\n2026-12-01,1", "Date,Description,Amount\n", "a,\"b\nc", "\u0000\u0001"].each do |text|
        expect_raises(Refusal) { BankLines::Statement.read(text) }
      end
    end
  end

  describe "Importing a statement" do
    head = "Date,Description,Amount\n"

    it "adds each line once, and two equal ones when the statement has two" do
      company = Company.new
      twice = head + "2026-12-23,SPEC PARKING,-5.00\n2026-12-23,SPEC PARKING,-5.00\n"
      JSON.parse(import(company, twice).body).should eq(JSON.parse(%({"kind": "statement", "added": 2, "known": 0})))
      JSON.parse(import(company, twice + "2026-12-24,SPEC TAXI,-9.00\n").body).should eq(JSON.parse(%({"kind": "statement", "added": 1, "known": 2})))
      company.books["bankLines"].as_a.count { |line| line["description"] == "SPEC PARKING" }.should eq(2)
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "refuses a file that does not say for certain which way money went" do
      typed = "Date,Description,Amount,Type\n2026-12-22,SHOP,4.00,Debit\n"
      ["Check", "Fee", "", "Debit card refund"].each do |type|
        expect_raises(Refusal, "which way") { BankLines::Statement.read("#{typed}2026-12-23,OTHER,88.88,#{type}\n") }
      end
      expect_raises(Refusal, "which way") { BankLines::Statement.read("Date,Description,Amount,Type\n2026-12-23,REFUND,10.01,DEBIT_CARD\n") }
      BankLines::Statement.read("#{typed}2026-12-23,OTHER,88.88, CR \n").map(&.amount).should eq([-400, 8888])
    end

    it "tells lines apart that differ only in letters that are not Latin" do
      company = Company.new
      import(company, head + "2026-12-23,株式会社 12,-9.00\n")
      JSON.parse(import(company, head + "2026-12-23,有限会社 12,-9.00\n").body)["added"].should eq(1)
    end

    it "tells lines apart that have no Latin letters" do
      company = Company.new
      import(company, head + "2026-12-23,Магазин,-5.00\n")
      JSON.parse(import(company, head + "2026-12-23,Аптека,-5.00\n2026-12-23,МАГАЗИН,-5.00\n").body).should eq(JSON.parse(%({"kind": "statement", "added": 1, "known": 1})))
    end

    it "refuses more money than the books can hold" do
      company = Company.new
      import(company, head + "2026-12-23,X,100000000.00\n").body.should contain("more than one line can be for")
      rows = (1..101).join { |number| "2026-12-23,NR #{number},99999999.99\n" }
      import(company, head + rows).body.should contain("more than these books can")
    end

    it "explains a line from a locked month with today's date" do
      company = Company.new
      line = company.books["bankLines"].as_a.find! { |one| one["on"].as_s.starts_with?("2026-11") && one["match"]? }
      undone = company.send("/v1/bank-lines/#{line["id"]}/unmatch", {revision: line["revision"]})
      undone.status_code.should eq(200)
      again = company.send("/v1/bank-lines/#{line["id"]}/match", {revision: line["revision"].as_i + 1, how: line["match"]["how"]})
      {again.status_code, again.body[0, 200]}.should eq({200, again.body[0, 200]})
      JSON.parse(again.body)["entries"].as_a.map(&.["postingDate"]).uniq!.should eq(["2026-12-24"])
      Books::CheckService.problems(company.org_id).should be_empty
    end

    it "knows a line that was there before the first import" do
      company = Company.new
      line = company.books["bankLines"].as_a.first
      text = head + "#{line["on"]},#{line["description"].as_s.downcase},#{Money.format(line["amount"].as_i64).delete(',')}\n"
      JSON.parse(import(company, text).body)["known"].should eq(1)
    end

    it "refuses a line that could never be matched, and adds none of the others" do
      company = Company.new
      before = company.books["bankLines"].size
      import(company, head + "2026-12-23,FINE,1.00\n2026-12-25,X,1.00\n").body.should contain("has not come yet")
      import(company, head + "2026-12-23,FINE,1.00\n2026-11-02,X,1.00\n").body.should contain("in a closed period")
      company.books["bankLines"].size.should eq(before)
    end

    it "asks for matching only where a company wants that" do
      company = Company.new
      import(company, head + "2026-12-23,SPEC ONE,1.00\n")
      company.books["matching"].as_bool.should be_true
      careful = Company.new
      sql "UPDATE organizations SET auto_match = false WHERE id = $1", careful.org_id
      import(careful, head + "2026-12-23,SPEC ONE,1.00\n")
      careful.books["matching"]?.should be_nil
    end
  end

  describe Work::BankMatching do
    it "matches only what has one exact answer, as the bank agent, and leaves an undone match alone" do
      company = Company.new
      waiting = Books.change(company.org_id, &.waiting_items)
      item = waiting.find! { |one| waiting.count { |other| other.net == one.net && other.inward == one.inward } == 1 }
      amount = Money.format(item.inward ? item.net : -item.net).delete(',')
      text = "Date,Description,Amount\n2026-12-24,SPEC EXACT,#{amount}\n2026-12-24,SPEC MYSTERY,-1.23\n"
      company.send("/v1/bank-lines/import", {name: "x.csv", content: text}).status_code.should eq(200)
      open = company.books["bankLines"].as_a.reject(&.["match"]?)

      work = Work::Item.new(id: 0_i64, org_id: company.org_id, kind: "match", key: "spec", input: JSON.parse(%({"after": 0})), attempts: 0)
      Work::BankMatching.perform(work)
      matched = company.books["bankLines"].as_a.select { |line| line["match"]? && open.any? { |was| was["id"] == line["id"] } }
      matched.map(&.["description"]).should eq(["SPEC EXACT"])
      matched.first["match"]["by"].should eq("agent-bank")
      Books::CheckService.problems(company.org_id).should be_empty

      line = matched.first
      company.send("/v1/bank-lines/#{line["id"]}/unmatch", {revision: line["revision"]}).status_code.should eq(200)
      Work::BankMatching.perform(work)
      company.books["bankLines"].as_a.find! { |found| found["id"] == line["id"] }["match"]?.should be_nil
    end
  end
end
