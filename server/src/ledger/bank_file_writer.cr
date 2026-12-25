module Northstar
  # The file a bank takes payments from, in the format of NACHA: lines of 94 characters, in blocks of ten.
  # The interface has the same rule in `src/ledger/bank-file.ts`.
  class BankFileWriter
    LINE             = 94
    LINES_IN_A_BLOCK = 10
    CREDITS          = {AccountKind::CHECKING => "22", AccountKind::SAVINGS => "32"}
    DEBITS           = {AccountKind::CHECKING => "27", AccountKind::SAVINGS => "37"}

    private record Entry, line : String, routing : String, debit : Cents, credit : Cents

    private record Totals, entries : Int32, hash : Int64, debit : Cents, credit : Cents do
      def self.of(entries : Array(Entry)) : self
        new(entries.size, entries.sum(0_i64, &.routing[0, 8].to_i64), entries.sum(0_i64, &.debit), entries.sum(0_i64, &.credit))
      end
    end

    # Banks take plain capitals only. Nothing may be left of a name in other letters.
    def self.plain(text : String) : String
      text.unicode_normalize(:nfkd).gsub(/\p{M}/, "").upcase.gsub(/[^A-Z0-9 .&\/-]+/, " ").gsub(/ +/, " ").strip
    end

    @traced = 0
    @settings : BankFileSettings

    def initialize(@file : BankFile)
      @settings = @file.settings
    end

    def write : String
      entries = [] of Entry
      batches = batches()
      body = batches.flat_map { |code, payments, place| batch(code, payments, place, entries) }
      blocks = (body.size + 2 + LINES_IN_A_BLOCK - 1) // LINES_IN_A_BLOCK
      lines = [header] + body + [control(batches.size, blocks, Totals.of(entries))]
      (blocks * LINES_IN_A_BLOCK - lines.size).times { lines << "9" * LINE }
      raise ArgumentError.new("A line of the bank file has the wrong length") if lines.any? { |line| line.size != LINE }
      lines.join { |line| "#{line}\r\n" }
    end

    private def batches : Array({String, Array(FilePayment), String})
      companies, people = @file.payments.partition(&.business)
      [{"CCD", companies}, {"PPD", people}].reject(&.[1].empty?).map_with_index { |(code, paid), index| {code, paid, digits(index + 1, 7)} }
    end

    private def header : String
      String.build do |line|
        line << "101" << @settings.routing.rjust(10) << @settings.origin_id.rjust(10) << short(@file.created_on) << @file.created_at
        line << @file.modifier << "094" << "10" << "1" << words(@settings.bank_name, 23) << words(@settings.company_name, 23)
        line << words(@file.number.to_s, 8)
      end
    end

    private def batch(code : String, payments : Array(FilePayment), place : String, all : Array(Entry)) : Array(String)
      entries = payments.map { |payment| credit(payment) }
      if account = @settings.balanced_by
        entries << debit(account, Totals.of(entries).credit)
      end
      all.concat(entries)
      [batch_header(code, place)] + entries.map(&.line) + [batch_control(place, Totals.of(entries))]
    end

    private def batch_header(code : String, place : String) : String
      String.build do |line|
        line << "5" << service << words(@settings.company_name, 16) << words(run, 20) << company << code << "PAYMENT".ljust(10)
        line << short(@file.created_on) << short(@file.pay_on) << "   " << "1" << bank << place
      end
    end

    private def batch_control(place : String, totals : Totals) : String
      String.build do |line|
        line << "8" << service << digits(totals.entries, 6) << hashed(totals.hash) << digits(totals.debit, 12)
        line << digits(totals.credit, 12) << company << " " * 25 << bank << place
      end
    end

    private def control(batches : Int32, blocks : Int32, totals : Totals) : String
      String.build do |line|
        line << "9" << digits(batches, 6) << digits(blocks, 6) << digits(totals.entries, 8) << hashed(totals.hash)
        line << digits(totals.debit, 12) << digits(totals.credit, 12) << " " * 39
      end
    end

    private def credit(payment : FilePayment) : Entry
      line = entry(CREDITS[payment.account.kind], payment.account, payment.amount, payment.reference, payment.holder)
      Entry.new(line, payment.account.routing, 0_i64, payment.amount)
    end

    private def debit(account : BankAccount, amount : Cents) : Entry
      Entry.new(entry(DEBITS[account.kind], account, amount, run, @settings.company_name), account.routing, amount, 0_i64)
    end

    private def entry(code : String, account : BankAccount, amount : Cents, reference : String, holder : String) : String
      @traced += 1
      String.build do |line|
        line << "6" << code << digits(account.routing, 9) << account.number.ljust(17) << digits(amount, 10) << words(reference, 15)
        line << words(holder, 22) << "  " << "0" << bank << digits(@traced, 7)
      end
    end

    private def bank : String
      @settings.routing[0, 8]
    end

    private def service : String
      @settings.balanced_by ? "200" : "220"
    end

    private def company : String
      @settings.company_id.rjust(10)
    end

    private def run : String
      "RUN #{@file.number}"
    end

    private def short(day : Day) : String
      day.to_s("%y%m%d")
    end

    private def words(text : String, width : Int32) : String
      BankFileWriter.plain(text)[0, width].ljust(width)
    end

    # Refuses what does not fit: a number that lost a digit is another number.
    private def digits(value : Int | String, width : Int32) : String
      text = value.to_s
      raise ArgumentError.new("#{width} digits cannot hold this") if text.size > width || !text.matches?(/\A[0-9]+\z/)
      text.rjust(width, '0')
    end

    # Only the last ten digits of the sum are kept.
    private def hashed(hash : Int64) : String
      digits(hash % 10_000_000_000, 10)
    end
  end
end
