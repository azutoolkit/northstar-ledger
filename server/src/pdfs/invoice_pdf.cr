require "./pdf"

module Northstar
  # An invoice or a deposit request on paper, in US Letter. The page behind its link shows the same (`src/features/invoices/paper.tsx`).
  class InvoicePdf
    LEFT   =  54
    RIGHT  = 558
    BOTTOM = 712
    MUTED  = "#5f5f68"
    LINE   = "#dedee3"
    # Where the numbers of each column end.
    QUANTITY = 376
    PRICE    = 462

    def self.write(paper : Paper, logo : Bytes?) : Bytes
      new(paper, logo.try { |bytes| Jpeg.of(bytes) }).write
    end

    def initialize(@paper : Paper, @logo : Jpeg?)
      @pdf = Pdf.new("#{@paper.title} from #{@paper.company}", @logo)
      @y = 0.0
    end

    def write : Bytes
      begin_page
      heading
      parties
      items
      totals
      note
      instructions
      footers
      @pdf.to_slice
    end

    private def begin_page : Nil
      @pdf.add_page
      @pdf.box(0, 0, Pdf::WIDTH, 6, @paper.color)
      @y = 54.0
    end

    # Goes to the next page when this one has no room for so much more.
    private def need(height : Number) : Bool
      return false if @y + height <= BOTTOM
      begin_page
      true
    end

    private def heading : Nil
      right = @paper.title
      size = Font::SEMIBOLD.width(right, 22) > 230 ? 13 : 22
      @pdf.text_right(shorten(right, 230, Font::SEMIBOLD, size), RIGHT, @y + 18, Font::SEMIBOLD, size, @paper.color)
      if logo = @logo
        scale = {170 / logo.width, 52 / logo.height}.min
        @pdf.picture(LEFT, @y, logo.width * scale, logo.height * scale)
        @y += logo.height * scale + 14
      end
      lines(@paper.company, 250, Font::SEMIBOLD, @logo ? 11 : 17, @logo ? 15 : 21)
      lines(@paper.address || "", 250, color: MUTED)
      @y = {@y, 54.0 + 40}.max + 30
    end

    private def parties : Nil
      top = @y
      label(@paper.request ? "For" : "Billed to", LEFT)
      lines(@paper.customer, 230, Font::SEMIBOLD, 11, 15)
      lines(@paper.customer_address || "", 230, color: MUTED)
      below, @y = @y, top
      names = @paper.request ? {"Date", "Pay by"} : {"Invoice date", "Due date"}
      { {names[0], @paper.issue_date}, {names[1], @paper.due_date} }.each do |name, day|
        @y += 14
        @pdf.text(name, 340, @y, color: MUTED)
        @pdf.text_right(day.to_s("%B %-d, %Y"), RIGHT, @y)
      end
      @y += 26
      @pdf.text(@paper.standing, 340, @y, Font::SEMIBOLD, 11)
      @pdf.text_right("$#{Money.format(@paper.due)}", RIGHT, @y + 2, Font::SEMIBOLD, 17) if @paper.due > 0
      @y = {below, @y}.max + 36
    end

    private def items : Nil
      item_heading
      @paper.items.each do |item|
        lines = Pdf.wrap(item.description, 270)
        item_heading if need({lines.size, 6}.min * 14 + 14)
        @y += 6
        lines.each_with_index do |line, index|
          # A very long description goes on over the page.
          item_heading if need(20)
          @y += 14
          @pdf.text(line, LEFT, @y)
          amounts(item) if index == 0
        end
        @y += 8
        rule
      end
    end

    private def amounts(item : PaperItem) : Nil
      @pdf.text_right(item.quantity.format, QUANTITY, @y)
      @pdf.text_right(Money.format(item.unit_price), PRICE, @y)
      @pdf.text_right(Money.format(item.total), RIGHT, @y)
    end

    private def item_heading : Nil
      @y += 10
      @pdf.text("Item", LEFT, @y, size: 9, color: MUTED)
      @pdf.text_right("Quantity", QUANTITY, @y, size: 9, color: MUTED)
      @pdf.text_right("Price", PRICE, @y, size: 9, color: MUTED)
      @pdf.text_right("Amount", RIGHT, @y, size: 9, color: MUTED)
      @y += 8
      rule
    end

    private def totals : Nil
      need(130)
      @y += 8
      total("Subtotal", @paper.subtotal) if @paper.tax > 0
      total("Sales tax, #{@paper.tax_rate}", @paper.tax) if @paper.tax > 0
      total("Total in US dollars", @paper.total, Font::SEMIBOLD)
      total("Paid", -@paper.paid) if @paper.paid > 0
      @paper.deposited.try { |covered| total("Deposit", -covered) }
      total("Credited", -@paper.credited) if @paper.credited > 0
      return if @paper.due == 0 || @paper.due == @paper.total
      total("Amount due", @paper.due, Font::SEMIBOLD)
    end

    private def total(name : String, amount : Cents, font : Font = Font::REGULAR) : Nil
      @y += 18
      @pdf.text(name, 340, @y, font, color: font == Font::REGULAR ? MUTED : "#18181b")
      @pdf.text_right(Money.format(amount), RIGHT, @y, font)
    end

    private def note : Nil
      return unless note = @paper.note
      need(60)
      @y += 24
      lines(note, 470, color: MUTED)
    end

    private def instructions : Nil
      text = @paper.instructions
      return if text.nil? || @paper.due == 0
      height = Pdf.wrap(text, 470).size * 14 + 40
      need(height + 30)
      @y += 30
      @pdf.box(LEFT, @y, 3, height - 8, @paper.color)
      @y += 4
      label("How to pay", LEFT + 16)
      lines(text, 470, x: LEFT + 16)
    end

    private def footers : Nil
      @pdf.pages.times do |index|
        @pdf.on_page(index) do
          @pdf.text(shorten("#{@paper.company}, #{@paper.title.downcase(:fold)}", 400, Font::REGULAR, 8), LEFT, 756, size: 8, color: MUTED)
          @pdf.text_right("Page #{index + 1} of #{@pdf.pages}", RIGHT, 756, size: 8, color: MUTED)
        end
      end
    end

    private def label(text : String, x : Number) : Nil
      @y += 10
      @pdf.text(text, x, @y, size: 9, color: MUTED)
      @y += 4
    end

    private def lines(text : String, width : Number, font : Font = Font::REGULAR, size : Number = 10, leading : Number = 14, color : String = "#18181b", x : Number = LEFT) : Nil
      Pdf.wrap(text, width, font, size).each do |line|
        @y += leading
        @pdf.text(line, x, @y, font, size, color)
      end
    end

    private def shorten(text : String, width : Number, font : Font, size : Number) : String
      lines = Pdf.wrap(text, width, font, size)
      lines.size > 1 ? "#{Pdf.wrap(text, width - size, font, size).first}…" : text
    end

    private def rule : Nil
      @pdf.box(LEFT, @y, RIGHT - LEFT, 0.7, LINE)
    end
  end
end
