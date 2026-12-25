module Northstar
  # Sets up the file a company brings to its bank, with what the bank told it to write in there.
  class BankFiles::UpdateService
    # Banks give out letters and digits.
    ID = /\A[A-Z0-9]{1,10}\z/

    def initialize(@member : Member)
    end

    def call(settings : BankFileSettings) : BankFiles::ShowResponse
      check(settings)
      Books.change(@member.org_id) do |books|
        Northstar.refuse("wrong_state", "A sample company writes made-up files.") if books.organization.fixed_now
        # Asked again under the lock: they may not own the company any more.
        Northstar.refuse("not_allowed", "Only an owner can change this.") unless books.owner?(@member.id)
        books.save_bank_file_settings(settings, by: @member.id)
        BankFiles::ShowResponse.new(settings: books.bank_file_shown)
      end
    end

    private def check(settings : BankFileSettings) : Nil
      {settings.bank_name, settings.company_name}.each do |name|
        Northstar.refuse("invalid_input", "Write the names in Latin letters, as banks do.") if BankFileWriter.plain(name).empty?
      end
      {settings.routing, settings.balanced_by.try(&.routing)}.each do |routing|
        Northstar.refuse("invalid_input", "This is not the routing number of a bank in the United States.") if routing && !BankAccount.routing?(routing)
      end
      {settings.origin_id, settings.company_id}.each do |id|
        Northstar.refuse("invalid_input", "The numbers your bank gave you have up to 10 letters and digits.") unless id.matches?(ID)
      end
      account = settings.balanced_by
      Northstar.refuse("invalid_input", "An account number has 4 to 17 digits.") if account && !BankAccount.number?(account.number)
    end
  end
end
