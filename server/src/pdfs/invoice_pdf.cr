require "./paper_pdf"

module Northstar
  # An invoice or a deposit request on paper, in US Letter. The page behind its link shows the same (`src/features/invoices/paper.tsx`).
  class InvoicePdf
    include PaperPdf

    # Where the numbers of each column end.
    QUANTITY = 376
    PRICE    = 462

    def self.write(paper : Paper, logo : Bytes?) : Bytes
      new(paper, logo.try { |bytes| Jpeg.of(bytes) }).write
    end

    def initialize(@paper : Paper, @logo : Jpeg?)
      @pdf = Pdf.new("#{@paper.title} from #{@paper.company}", @logo)
    end

    private def body : Nil
      parties
      items
      totals
      note
      instructions if @paper.due > 0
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
  end
end
