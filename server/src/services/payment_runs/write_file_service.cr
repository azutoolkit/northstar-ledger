module Northstar
  # Writes the file of a payment that is being released, with the numbers its vendors confirmed.
  class PaymentRuns::WriteFileService
    # Tells the files of one day apart.
    MARKS = ('A'..'Z').to_a + ('0'..'9').to_a

    def initialize(@books : Books, @now : Time)
    end

    def call(run : PaymentRun, pay_on : Day) : String
      settings = @books.bank_file_settings || Northstar.refuse("wrong_state", PaymentRuns::CreateService::NOT_SET_UP[PaymentWay::FILE])
      accounts = @books.vendor_accounts.index_by(&.id)
      today = Dates.of(@now)
      BankFileWriter.new(BankFile.new(
        settings: settings, number: run.number, created_on: today, created_at: @now.to_s("%H%M"),
        modifier: MARKS[(run.number - 1) % MARKS.size].to_s, pay_on: pay_on,
        payments: run.items.map { |item| payment(item, accounts[item.account_id]) },
      )).write
    end

    private def payment(item : PaymentItem, account : VendorAccount) : FilePayment
      FilePayment.new(holder: account.holder, account: @books.numbers_of(account), business: account.business, amount: item.amount, reference: item.number)
    end
  end
end
