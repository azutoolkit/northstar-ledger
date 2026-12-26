require "./pdf"

module Northstar
  # What a customer gets on paper, in US Letter, under the company's name and in its color.
  module PaperPdf
    LEFT   =  54
    RIGHT  = 558
    BOTTOM = 712
    MUTED  = "#5f5f68"
    LINE   = "#dedee3"

    @y = 0.0
    @logo : Jpeg?
    @pdf : Pdf

    # What is between the heading and how to pay.
    private abstract def body : Nil

    def write : Bytes
      begin_page
      heading
      body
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

    private def instructions : Nil
      text = @paper.instructions || return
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
