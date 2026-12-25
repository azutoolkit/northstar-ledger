require "./spec_helper"
require "./support/office"

# What a connected bank says, and what the books make of it.
module Northstar::Specs
  # A bank that tells a company what it wants, under names of its own.
  private class Teller
    getter office = Office.new
    property service = "plaid"
    property account = "A-1"
    property from : Day = Time::UNIX_EPOCH

    def day(number : Int32) : Day
      Azu::Clock.now.at_beginning_of_month + (number - 21).days
    end

    def line(id : String, on : Int32, amount : Int32, text : String = "SOMETHING") : BankNews::Line
      BankNews::Line.new(id, day(on), amount.to_i64 * 100, text)
    end

    def initialize
      @from = day(1)
      books { |books| books.start_with(day(-60).at_beginning_of_month) }
    end

    def books(& : Books -> T) : T forall T
      Books.change(@office.org_id) { |books| yield books }
    end

    def import(*lines : {Int32, Int32}) : BankLines::ImportResponse
      import(lines.to_a)
    end

    def import(lines : Array({Int32, Int32})) : BankLines::ImportResponse
      books do |books|
        BankLines::ImportService.new(books, @office.person_id, books.now).call(lines.map { |date, amount| BankLines::Statement::Line.new(day(date), amount.to_i64 * 100, "FROM A FILE #{amount}") })
      end
    end

    def say(*lines : BankNews::Line, gone = [] of String) : Nil
      tell(lines.to_a, gone)
    end

    def tell(lines : Array(BankNews::Line), gone = [] of String) : Nil
      books { |books| BankLines::ReceiveService.new(books, "agent-bank", books.now).call(service, account, BankNews.new(lines, gone), from) }
      problems.should be_empty
    end

    # What is in the books: day, dollars, and whether it is explained.
    def lines : Array(BankLine)
      books(&.bank_lines_between(day(-200), day(200))).sort_by { |line| {line.on, line.takes_back ? 1 : 0, line.id} }
    end

    def amounts : Array(Int64)
      lines.map(&.amount.// 100)
    end

    def balance : Int64
      books(&.organization.bank_balance) // 100
    end

    def match(line : BankLine, account : String = "5100") : Nil
      books { |books| BankLines::MatchService.new(books, @office.person_id, books.now).call(line.id, line.revision, AccountMatch.from_json({kind: "account", account: account}.to_json)) }
    end

    def lock_until(day : Day) : Nil
      Specs.sql("UPDATE accounting_periods SET status = 'LOCKED' WHERE org_id = $1 AND end_date < $2", @office.org_id, day)
    end

    def problems : Array(String)
      Books::CheckService.problems(@office.org_id)
    end
  end

  describe "Lines from a connected bank" do
    it "are added once, however often they are told" do
      bank = Teller.new
      2.times { bank.say(bank.line("a", 3, 50), bank.line("b", 3, 50), bank.line("c", 5, -20)) }
      bank.amounts.should eq [50, 50, -20]
      bank.balance.should eq 80
    end

    it "are not added again when a statement had them, on other days and in other words" do
      bank = Teller.new
      bank.import({2, 50}, {5, 50}, {6, -20})
      bank.say(bank.line("a", 4, 50), bank.line("b", 6, 50), bank.line("c", 4, -20), bank.line("d", 7, -20))
      bank.amounts.should eq [50, -20, 50, -20]
      bank.balance.should eq 60
    end

    it "come to the same through a file, one bank, the same again, another, and a file" do
      bank = Teller.new
      bank.import({2, 100}, {4, -30}, {4, -30}, {9, 70})
      said = {"1": {3, 100}, "2": {4, -30}, "3": {6, -30}, "4": {8, 70}, "5": {12, -30}}
      { {"plaid", "A-1"}, {"plaid", "A-2"}, {"mercury", "M-1"} }.each do |service, account|
        bank.service, bank.account = service, account
        said.each { |id, (date, amount)| bank.say(bank.line("#{account}-#{id}", date, amount)) } if service == "mercury"
        bank.tell(said.map { |id, (date, amount)| bank.line("#{account}-#{id}", date, amount) }) unless service == "mercury"
        {bank.lines.size, bank.balance}.should eq({5, 80})
      end
      Specs.sql(<<-SQL, bank.office.org_id, bank.office.person_id)
        INSERT INTO connections (org_id, service, account_id, account_name, places, status, connected_by, connected_at, began_at, worked_at, revision)
        VALUES ($1, 'mercury', 'M-1', 'Bank', '[]', 'DISCONNECTED', $2, now(), now(), now(), 1)
        SQL
      bank.import({3, 100}, {5, -30}, {5, -30}, {9, 70}, {13, -30}).added.should eq 0
      bank.import({13, -30}, {13, -30}, {13, 5}).added.should eq 2
    end

    it "count from a day on, except those the books have" do
      bank = Teller.new
      bank.import({4, 50})
      bank.from = bank.day(5)
      bank.say(bank.line("old", 1, 7), bank.line("a", 3, 50), bank.line("b", 5, 8))
      bank.amounts.should eq [50, 8]
      # It is left alone later too, whatever becomes of it.
      bank.tell([] of BankNews::Line, ["old", "never"])
      bank.amounts.should eq [50, 8]
    end

    it "cancel each other out when the bank takes one back" do
      bank = Teller.new
      bank.say(bank.line("a", 3, 50, "HARBOR INN"))
      2.times { bank.tell([] of BankNews::Line, ["a"]) }
      taken, taker = bank.lines
      {taker.amount, taker.takes_back, taker.description, bank.balance}.should eq({-5000, taken.id, "Taken back by the bank: HARBOR INN", 0})
      [taken, taker].map(&.match.try(&.how.kind)).should eq ["cancel", "cancel"]
      # The bank thinks again.
      bank.say(bank.line("a", 3, 50))
      {bank.balance, bank.lines.count(&.match.nil?)}.should eq({50, 1})
      bank.tell([] of BankNews::Line, ["a"])
      bank.balance.should eq 0
    end

    it "wait for a person when what was taken back was matched" do
      bank = Teller.new
      bank.say(bank.line("a", 3, -50))
      bank.match(bank.lines.first)
      bank.tell([] of BankNews::Line, ["a"])
      bank.lines.map(&.match.try(&.how.kind)).should eq ["account", nil]
    end

    it "follow a line that gets another name, day or text, and replace one that gets another amount" do
      bank = Teller.new
      bank.say(bank.line("a", 3, 50))
      bank.match(bank.lines.first, "4010")
      bank.say(bank.line("b", 5, 50, "OTHER"), gone: ["a"])
      bank.say(bank.line("b", 6, 50, "ANOTHER"))
      bank.lines.map { |line| {line.on, line.description, line.match.nil?} }.should eq [{bank.day(3), "SOMETHING", false}]
      bank.say(bank.line("b", 6, 60))
      bank.amounts.sort.should eq [-50, 50, 60]
      {bank.balance, bank.lines.count(&.match.nil?)}.should eq({60, 2})
    end

    it "count from the first open day when their month is locked" do
      bank = Teller.new
      bank.say(bank.line("a", -15, 50))
      open = bank.day(1).at_beginning_of_month.shift(months: 1)
      bank.lock_until(open)
      bank.from = bank.day(-30)
      bank.say(bank.line("b", -14, 9, "LATE"), gone: ["a"])
      bank.lines.last(2).each(&.on.should eq(open))
      bank.lines.map(&.description).should contain("LATE (#{bank.day(-14).to_s("%B %-d, %Y")})")
      # Another connection knows them by the day the bank said.
      bank.account = "A-2"
      bank.say(bank.line("z", -13, 9, "LATE"))
      bank.balance.should eq 9
    end

    it "are recognized before the day they count from, and what becomes of them counts" do
      bank = Teller.new
      bank.import({1, 500}, {20, 7})
      bank.from = bank.day(6)
      bank.say(bank.line("a", 1, 500), bank.line("b", 20, 7))
      bank.say(bank.line("b", 20, 7), gone: ["a"])
      bank.balance.should eq 7
    end

    it "move nothing when they are nothing" do
      bank = Teller.new
      bank.say(bank.line("a", 3, 0), bank.line("b", 4, 50))
      bank.amounts.should eq [50]
      bank.say(bank.line("b", 4, 0))
      {bank.balance, bank.lines.count(&.match.nil?)}.should eq({0, 0})
    end

    it "are all there when the same amount comes day after day" do
      bank = Teller.new
      bank.import((-2..16).map { |date| {date, -150} })
      bank.from = bank.books { |books| Connections::BankStart.day(books) }.as(Day)
      {"A-1" => 17, "A-2" => 20}.each do |account, last|
        bank.account = account
        (last..last + 2).each { |till| bank.tell((-5..till).map { |date| bank.line("#{account}#{date}", date, -150) }) }
      end
      bank.lines.size.should eq (-2..22).size
    end

    it "find the nearest of the ones that are alike, though the past comes later" do
      bank = Teller.new
      bank.import({1, 50}, {5, 50}, {8, 50})
      bank.say(bank.line("b", 5, 50), bank.line("c", 8, 50))
      bank.say(bank.line("a", 1, 50))
      bank.balance.should eq 150
      # As many as possible come first.
      bank = Teller.new
      bank.import({1, 50}, {4, 50})
      bank.say(bank.line("a", 4, 50), bank.line("b", 8, 50))
      bank.balance.should eq 100
    end

    it "do not come back with a file that has both the payment and its return" do
      bank = Teller.new
      bank.import({3, 50}, {9, 1})
      bank.say(bank.line("a", 3, 50), bank.line("b", 9, 1))
      bank.tell([] of BankNews::Line, ["a"])
      bank.import({3, 50}, {9, 1}).added.should eq 0
      bank.import({3, 50}, {12, -50}, {9, 1}).added.should eq 0
      bank.balance.should eq 1
    end

    it "come to the same whatever a file had, and however much of the past comes at first" do
      60.times do |seed|
        random = Random.new(seed)
        bank = Teller.new
        truth = Array.new(random.rand(5..25)) { {random.rand(-9..21), [-150, -150, 50].sample(random)} }.sort!
        filed_until = random.rand(5..18)
        filed = truth.select { |(date, _)| date <= filed_until }
        bank.import(filed) unless filed.empty?
        # The books go back to the first line of the file, or to what somebody chose.
        start = filed.empty? ? -10 : filed.min_of(&.first)
        bank.from = filed.empty? ? bank.day(start) : bank.books { |books| Connections::BankStart.day(books) }.as(Day)
        %w[one two].each do |account|
          bank.account = account
          lines = truth.map_with_index { |(date, amount), index| bank.line("#{account}#{index}", date, amount) }
          recent = bank.day(random.rand(0..9))
          bank.tell(lines.select(&.on.>=(recent)).shuffle!(random))
          2.times { bank.tell(lines.shuffle(random)) }
        end
        {seed, bank.balance}.should eq({seed, truth.sum(&.last).to_i64})
      end
    end

    it "are noticed by the check when something else touches them" do
      bank = Teller.new
      bank.say(bank.line("a", 3, 50))
      bank.tell([] of BankNews::Line, ["a"])
      taker = bank.lines.find!(&.takes_back)
      Specs.sql("UPDATE bank_lines SET match = NULL WHERE org_id = $1 AND id = $2", bank.office.org_id, taker.id)
      # Both sides of the pair are named.
      bank.problems.sort.should eq [taker.id, taker.takes_back.as(String)].sort.map { |id| "Bank line #{id} does not agree with the one it undoes" }
    end
  end
end
