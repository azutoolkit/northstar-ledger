require "./spec_helper"

module Northstar::Specs
  LOCK = "#{__DIR__}/../azu.contracts.lock"

  describe "The contracts" do
    # A change here is a change of what the ledger promises. `UPDATE_LOCK=1 crystal spec spec/contracts_spec.cr`
    # accepts it, and the diff is there to be reviewed.
    it "are the ones that were agreed" do
      File.write(LOCK, Azu::Contract::Lock.to_json(APP)) if ENV["UPDATE_LOCK"]?
      Azu::Contract::Lock.to_json(APP).should eq File.read(LOCK)
    end

    it "stop an entry that does not balance before it reaches the database" do
      Books.change(Company.new.org_id) do |books|
        lines = [JournalLine.debit("5100", 100_i64), JournalLine.credit("1010", 99_i64)]
        draft = EntryDraft.new(books.now.at_beginning_of_day, Source.new(type: SourceType::BANK, id: "x"), "Spec", lines, "x")
        expect_raises(Azu::Contract::Violation) { JournalPoster.new(books, "elena", books.now).append(draft) }
      end
    end
  end
end
