require "compress/zlib"
require "../ledger/letterhead"
require "./font"

module Northstar::Work
  # Writes a PDF file: pages with text, filled boxes and one picture. Places are in points from the top left corner.
  class Pdf
    WIDTH  = 612
    HEIGHT = 792

    def initialize(@title : String, @picture : Jpeg? = nil)
      @pages = [] of IO::Memory
      @used = {} of Font => Hash(Int32, Char)
    end

    def add_page : Nil
      @pages << IO::Memory.new
    end

    def pages : Int32
      @pages.size
    end

    # Draws on another page than the last one while the block runs.
    def on_page(index : Int32, &) : Nil
      last = @pages.size - 1
      @pages.swap(index, last)
      yield
    ensure
      @pages.swap(index, last) if last
    end

    # `y` is where the letters stand.
    def text(text : String, x : Number, y : Number, font : Font = Font::REGULAR, size : Number = 10, color : String = "#18181b") : Nil
      used = @used[font] ||= {} of Int32 => Char
      glyphs = String.build do |codes|
        text.unicode_normalize.each_char do |letter|
          glyph = font.glyph(letter)
          used[glyph] ||= letter
          codes << glyph.to_s(16).rjust(4, '0')
        end
      end
      page << "BT " << paint(color) << " /" << font.name << ' ' << size << " Tf " << place(x, y) << " Td <" << glyphs << "> Tj ET\n"
    end

    def text_right(text : String, x : Number, y : Number, font : Font = Font::REGULAR, size : Number = 10, color : String = "#18181b") : Nil
      text(text, x - font.width(text.unicode_normalize, size), y, font, size, color)
    end

    def box(x : Number, y : Number, width : Number, height : Number, color : String) : Nil
      page << paint(color) << ' ' << place(x, y + height) << ' ' << number(width) << ' ' << number(height) << " re f\n"
    end

    def picture(x : Number, y : Number, width : Number, height : Number) : Nil
      page << "q " << number(width) << " 0 0 " << number(height) << ' ' << place(x, y + height) << " cm /Picture Do Q\n"
    end

    # A text in lines no wider than `width`. A word that is longer than a line is cut.
    def self.wrap(text : String, width : Number, font : Font = Font::REGULAR, size : Number = 10) : Array(String)
      text.unicode_normalize.lines.flat_map do |paragraph|
        lines = [""]
        paragraph.split.each do |word|
          longer = lines.last.empty? ? word : "#{lines.last} #{word}"
          next lines[-1] = longer if font.width(longer, size) <= width
          lines << "" unless lines.last.empty?
          word.each_char do |letter|
            lines << "" if font.width("#{lines.last}#{letter}", size) > width
            lines[-1] += letter
          end
        end
        lines
      end
    end

    def to_slice : Bytes
      File.new(@title, @pages.map(&.to_slice), @used, @picture).to_slice
    end

    private def page : IO::Memory
      @pages.last
    end

    private def paint(color : String) : String
      {1, 3, 5}.join(' ') { |digit| number(color[digit, 2].to_i(16) / 255) } + " rg"
    end

    private def place(x : Number, y : Number) : String
      "#{number(x)} #{number(HEIGHT - y)}"
    end

    private def number(value : Number) : String
      value.to_f.round(3).to_s
    end

    # The objects of the file, and the list at its end that says where each begins.
    private class File
      def initialize(@title : String, @pages : Array(Bytes), @fonts : Hash(Font, Hash(Int32, Char)), @picture : Jpeg?)
        @out = IO::Memory.new
        @starts = [] of Int32
      end

      def to_slice : Bytes
        @out << "%PDF-1.7\n%"
        @out.write(Bytes[0xE2, 0xE3, 0xCF, 0xD3, 0x0A])
        tree = @fonts.size * 5 + (@picture ? 1 : 0) + @pages.size * 2 + 1
        resources = write_resources
        kids = @pages.map do |page|
          content = stream(page)
          object("<< /Type /Page /Parent #{tree} 0 R /MediaBox [0 0 #{WIDTH} #{HEIGHT}] /Resources << #{resources} >> /Contents #{content} 0 R >>")
        end
        object("<< /Type /Pages /Count #{kids.size} /Kids [#{kids.join(' ') { |kid| "#{kid} 0 R" }}] >>")
        root = object("<< /Type /Catalog /Pages #{tree} 0 R /Lang (en-US) /ViewerPreferences << /DisplayDocTitle true >> >>")
        info = object("<< /Title #{words(@title)} /Producer (Northstar) >>")
        finish(root, info)
        @out.to_slice
      end

      private def write_resources : String
        fonts = @fonts.join(' ') { |font, used| "/#{font.name} #{write_font(font, used)} 0 R" }
        picture = @picture.try { |found| "/XObject << /Picture #{write_picture(found)} 0 R >>" }
        "/Font << #{fonts} >> #{picture}"
      end

      private def write_font(font : Font, used : Hash(Int32, Char)) : Int32
        file = stream(font.file, "/Length1 #{font.file.size}")
        about = object("<< /Type /FontDescriptor /FontName /#{font.name} /Flags 4 /FontBBox [#{font.box.join(' ')}] /ItalicAngle 0 " \
                       "/Ascent #{font.ascent} /Descent #{font.descent} /CapHeight 710 /StemV 80 /FontFile2 #{file} 0 R >>")
        widths = used.keys.sort!.join(' ') { |glyph| "#{glyph} [#{font.width(glyph)}]" }
        glyphs = object("<< /Type /Font /Subtype /CIDFontType2 /BaseFont /#{font.name} /CIDToGIDMap /Identity " \
                        "/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor #{about} 0 R /W [#{widths}] >>")
        letters = stream(letters_of(used).to_slice)
        object("<< /Type /Font /Subtype /Type0 /BaseFont /#{font.name} /Encoding /Identity-H /DescendantFonts [#{glyphs} 0 R] /ToUnicode #{letters} 0 R >>")
      end

      # Which letter each picture stands for, so the text can be searched, copied and read aloud.
      private def letters_of(used : Hash(Int32, Char)) : String
        parts = used.to_a.sort_by!(&.[0]).in_slices_of(100).join('\n') do |part|
          rows = part.join('\n') { |glyph, letter| "<#{hex(glyph)}> <#{letter.to_s.to_utf16.join { |unit| hex(unit) }}>" }
          "#{part.size} beginbfchar\n#{rows}\nendbfchar"
        end
        <<-CMAP
          /CIDInit /ProcSet findresource begin 12 dict begin begincmap
          /CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
          /CMapName /Adobe-Identity-UCS def /CMapType 2 def
          1 begincodespacerange <0000> <FFFF> endcodespacerange
          #{parts}
          endcmap CMapName currentdict /CMap defineresource pop end end
          CMAP
      end

      private def write_picture(picture : Jpeg) : Int32
        about = "/Type /XObject /Subtype /Image /Width #{picture.width} /Height #{picture.height} /BitsPerComponent 8 " \
                "/ColorSpace /#{picture.gray ? "DeviceGray" : "DeviceRGB"} /Filter /DCTDecode"
        raw(about, picture.bytes)
      end

      private def stream(content : Bytes, about : String = "") : Int32
        packed = IO::Memory.new
        Compress::Zlib::Writer.open(packed, &.write(content))
        raw("#{about} /Filter /FlateDecode", packed.to_slice)
      end

      private def raw(about : String, content : Bytes) : Int32
        begin_object
        @out << "<< " << about << " /Length " << content.size << " >>\nstream\n"
        @out.write(content)
        @out << "\nendstream\nendobj\n"
        @starts.size
      end

      private def object(content : String) : Int32
        begin_object
        @out << content << "\nendobj\n"
        @starts.size
      end

      private def begin_object : Nil
        @starts << @out.pos
        @out << @starts.size << " 0 obj\n"
      end

      private def finish(root : Int32, info : Int32) : Nil
        list = @out.pos
        @out << "xref\n0 " << @starts.size + 1 << "\n0000000000 65535 f \n"
        @starts.each { |start| @out << start.to_s.rjust(10, '0') << " 00000 n \n" }
        @out << "trailer\n<< /Size " << @starts.size + 1 << " /Root " << root << " 0 R /Info " << info << " 0 R >>\nstartxref\n" << list << "\n%%EOF\n"
      end

      private def words(text : String) : String
        "<FEFF#{text.to_utf16.join { |unit| hex(unit) }}>"
      end

      private def hex(number : Int) : String
        number.to_s(16).rjust(4, '0')
      end
    end
  end
end
