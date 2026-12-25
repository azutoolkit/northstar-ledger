require "./spec_helper"

# The interface wrote these files first (`src/data/server-fixtures.test.ts`), and its own tests read them by the
# published columns.
module Northstar::Specs
  BANK_FILES = JSON.parse(File.read("#{__DIR__}/fixtures/bank-files.json"))

  describe "A file for a bank" do
    it "is the one the interface writes" do
      BANK_FILES["files"].as_a.each do |sample|
        BankFileWriter.new(BankFile.from_json(sample["file"].to_json)).write.should eq sample["written"].as_s
      end
    end

    it "has no room for a number that is too long" do
      file = BankFile.from_json(BANK_FILES["files"][0]["file"].to_json)
      payment = file.payments.first.copy_with(amount: 10_000_000_000_i64)
      expect_raises(ArgumentError, "10 digits") { BankFileWriter.new(file.copy_with(payments: [payment])).write }
    end

    it "is meant for a banking day" do
      days = BANK_FILES["days"]
      first = Dates::WIRE.parse(days["from"].as_s)
      closed = (0...days["count"].as_i).map { |index| first + index.days }.reject { |day| BankingDays.bank?(day) }
      closed.map { |day| Dates::WIRE.format(day) }.should eq days["closed"].as_a.map(&.as_s)
      BankingDays.after(Time.utc(2026, 12, 24)).should eq Time.utc(2026, 12, 28)
    end
  end

  describe "The numbers of a bank account" do
    it "are checked" do
      %w[021000021 011401533 091000019].all? { |number| BankAccount.routing?(number) }.should be_true
      %w[021000012 000000000 02100002 0210000211 02100002a].any? { |number| BankAccount.routing?(number) }.should be_false
      BankAccount.routing?("021000021\n").should be_false
      %w[1234 123 123456789012345678 12a4].map { |number| BankAccount.number?(number) }.should eq [true, false, false, false]
    end
  end
end
