require "./paper_pdf"

module Northstar
  # A customer's statement on paper: what was owed before, every change with what was owed after it, and how late the rest is.
  class StatementPdf
    include PaperPdf

    # Where the text and the amounts of each column are.
    WHAT   = 128
    DUE    = 400
    AMOUNT = 476

    def self.write(paper : StatementPaper, logo : Bytes?) : Bytes
      new(paper, logo.try { |bytes| Jpeg.of(bytes) }).write
    end

    def initialize(@paper : StatementPaper, @logo : Jpeg?)
      @pdf = Pdf.new("#{@paper.title} from #{@paper.company}", @logo)
      @statement = @paper.statement
    end

    private def body : Nil
      customer
      column_heading
      row(@statement.from, "Owed before", nil, nil, @statement.before)
      balance = @statement.before
      changes = @statement.lines
      changes.each do |line|
        balance += line.amount
        row(line.on, line.label, (line.due_date if line.amount > 0 && !line.undone), line.amount, balance)
      end
      owed
      lateness
      deposits
      instructions if @statement.after > 0
    end

    private def customer : Nil
      top = @y
      label("For", LEFT)
      lines(@paper.customer, 230, Font::SEMIBOLD, 11, 15)
      lines(@paper.customer_address || "", 230, color: MUTED)
      below, @y = @y, top
      { {"From", @statement.from}, {"To", @statement.to} }.each do |name, day|
        @y += 14
        @pdf.text(name, 340, @y, color: MUTED)
        @pdf.text_right(@paper.long(day), RIGHT, @y)
      end
      @y += 26
      @pdf.text("Owed in US dollars", 340, @y, Font::SEMIBOLD, 11)
      @pdf.text_right(Money.format(@statement.after), RIGHT, @y + 2, Font::SEMIBOLD, 17)
      @y = {below, @y}.max + 26
    end

    private def column_heading : Nil
      @y += 10
      @pdf.text("Date", LEFT, @y, size: 9, color: MUTED)
      { {"Due", DUE}, {"Amount", AMOUNT}, {"Owed", RIGHT} }.each { |name, x| @pdf.text_right(name, x, @y, size: 9, color: MUTED) }
      @y += 8
      rule
    end

    private def row(on : Day, what : String, due : Day?, amount : Cents?, balance : Cents) : Nil
      column_heading if need(22)
      @y += 15
      @pdf.text(short(on), LEFT, @y, color: MUTED)
      @pdf.text(shorten(what, 210, Font::REGULAR, 10), WHAT, @y)
      @pdf.text_right(short(due), DUE, @y, color: MUTED) if due
      @pdf.text_right(Money.format(amount), AMOUNT, @y) if amount
      @pdf.text_right(Money.format(balance), RIGHT, @y)
      @y += 7
      rule
    end

    private def owed : Nil
      need(40)
      @y += 22
      @pdf.text("Owed on #{@paper.long(@statement.to)}", LEFT, @y, Font::SEMIBOLD, 11)
      @pdf.text_right(Money.format(@statement.after), RIGHT, @y, Font::SEMIBOLD, 11)
      @y += 8
    end

    private def lateness : Nil
      @statement.lateness.each do |name, amount|
        need(20)
        @y += 16
        @pdf.text(name, LEFT, @y, color: MUTED)
        @pdf.text_right(Money.format(amount), RIGHT, @y)
      end
    end

    private def deposits : Nil
      return if @statement.deposits == 0
      need(50)
      @y += 24
      lines("#{Money.format(@statement.deposits)} that you paid ahead is kept for you, and not taken off what is owed.", 470, color: MUTED)
    end

    private def short(day : Day) : String
      day.to_s("%b %-d, %Y")
    end
  end
end
