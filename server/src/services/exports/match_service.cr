require "./changing"

module Northstar
  # Says where our accounts go. What was sent stays where it is: this is for entries that go from now on.
  class Exports::MatchService
    include CommandService
    include Exports::Changing

    def call(matches : Hash(String, String?), revision : Int32) : Exports::ChangeResponse
      found = export(revision)
      matches.each do |code, outside_id|
        account = @books.chart.find?(code) || Northstar.refuse("invalid_input", "There is no account #{code}.")
        check(found, account, outside_id)
        @books.save_export_account(found, code, outside_id)
      end
      save(found)
    end

    private def check(export : Export, account : Account, outside_id : String?) : Nil
      unless outside_id
        Northstar.refuse("wrong_state", "Entries are going out. Choose another account for #{account.name} instead of none.") if export.first_day
        return
      end
      choice = export.choice(outside_id) || Northstar.refuse("invalid_input", "The account chosen for #{account.name} is not there any more. Look at the list again.")
      Northstar.refuse("invalid_input", "#{account.name} cannot go to #{choice.name}: #{choice.barred}.") if choice.barred
      return if choice.fits?(account)
      kind = Chart.result?(account.code) ? "revenue and spending" : "what the company has and owes"
      Northstar.refuse("invalid_input", "#{account.name} is about #{kind}, and #{choice.name} is not.")
    end
  end
end
