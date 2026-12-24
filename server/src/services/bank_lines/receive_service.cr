require "./adding"

module Northstar
  # Writes down what a connected bank says. Each of its lines is in the books once, however often it is told, and whether
  # it came from a statement, from an earlier connection or from this one. Nothing is ever removed: a line the bank does
  # not stand by any more gets another one that takes it back.
  class BankLines::ReceiveService
    include CommandService
    include BankLines::Adding

    alias News = BankNews::Line

    # Lines before `from` are only there to be recognized. If the books have them, what becomes of them later counts too. `service` and `account_id` are whose news it is. Answers
    # how many are new.
    def call(service : String, account_id : String, news : BankNews, from : Day) : Int32
      # Banks also list what moved nothing. Such a line is none, and one that becomes nothing is taken back.
      nothing, lines = news.lines.partition(&.amount.zero?)
      news = BankNews.new(lines, news.gone + nothing.map(&.outside_id))
      links = links_to(service, account_id, news)
      lines = links.transform_values { |link| @books.bank_line(link.line_id) || raise "Bank line #{link.line_id} is gone" }
      changed = news.lines.select { |one| lines[one.outside_id]?.try(&.amount.!= one.amount) }
      gone = (news.gone + changed.map(&.outside_id)).uniq!.select { |id| links.has_key?(id) }
      same, came = (news.lines - changed).partition { |one| links.has_key?(one.outside_id) }
      came += changed
      known = known(service, account_id, came)

      save = ->(link : BankLink) { @books.save_bank_link(service, account_id, link) }
      gone.each { |id| save.call(links[id].copy_with(live: false)) }
      same.each { |one| save.call(links[one.outside_id].copy_with(on: one.on)) if links[one.outside_id].on != one.on }
      # A bank may drop a line and send it again under another name.
      freed = gone.map { |id| Linkable.new(id: lines[id].id, on: links[id].on, amount: lines[id].amount) }
      came = link(came, freed, save) { |line| freed.delete(line) }
      came = link(came, known, save) { }.select { |one| one.on >= from || changed.includes?(one) }
      @books.add_bank_links(service, account_id, add_new(came))
      freed.each { |line| take_back(line.id) }
      came.size
    end

    private def links_to(service : String, account_id : String, news : BankNews) : Hash(String, BankLink)
      ids = (news.gone + news.lines.map(&.outside_id)).uniq!
      @books.bank_links(service, account_id, ids).to_h { |link| {link.outside_id, link} }
    end

    private def known(service : String, account_id : String, came : Array(News)) : Array(Linkable)
      return [] of Linkable if came.empty?
      first, last = came.minmax_of(&.on)
      @books.lines_not_at(service, account_id, first - Pairing::APART, last + Pairing::APART)
    end

    # Answers those that are none of these lines.
    private def link(came : Array(News), lines : Array(Linkable), save : BankLink ->, & : Linkable ->) : Array(News)
      pairs = Pairing.pairs(came.map { |one| {one.on, one.amount} }, lines.map { |line| {line.on, line.amount} })
      pairs.map { |mine, theirs| {came[mine], lines[theirs]} }.each do |one, line|
        save.call(BankLink.new(outside_id: one.outside_id, line_id: line.id, on: one.on, live: true))
        yield line
      end
      Pairing.left(came, pairs)
    end

    private def add_new(came : Array(News)) : Array(BankLink)
      Northstar.refuse("invalid_input", "With its lines the bank would hold more than these books can.") unless fits?(came.map(&.amount))
      came = came.sort_by(&.on)
      lines = came.map do |one|
        new_line(open_day(one.on), one.amount, dated(one.description, one.on))
      end
      add(lines)
      came.map_with_index { |one, index| BankLink.new(outside_id: one.outside_id, line_id: lines[index].id, on: one.on, live: true) }
    end

    # Nobody has to do anything if nobody said yet what the line was.
    private def take_back(id : String) : Nil
      taken = @books.bank_line(id) || raise "Bank line #{id} is gone"
      line = new_line(open_day(taken.on), -taken.amount, dated("Taken back by the bank: #{taken.description}", taken.on), takes_back: taken.id)
      @books.add_bank_line(line)
      BankMatching.match(@books, line, CancelMatch.new(taken.id)) unless taken.match
    end

    # A locked month stays as it is, so what comes late counts from the first day that is open.
    private def open_day(on : Day) : Day
      on = {on, Dates.of(@now)}.min
      return on if periods.any?(&.takes?(on))
      periods.find { |period| period.status.open? && period.start > on }.try(&.start) || Northstar.refuse("period_closed", "No month is open for a line of #{named(on)}.")
    end

    private def dated(description : String, on : Day) : String
      return CsvText.plain(description, Statement::MAX_TEXT) if open_day(on) == on
      day = " (#{named(on)})"
      CsvText.plain(description, Statement::MAX_TEXT - day.size) + day
    end

    private def named(on : Day) : String
      on.to_s("%B %-d, %Y")
    end

    private getter periods : Array(Period) { @books.periods }
  end
end
