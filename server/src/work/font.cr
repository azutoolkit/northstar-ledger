module Northstar::Work
  # What a PDF file needs to know of a TrueType font: which picture a letter has, and how wide it is.
  class Font
    REGULAR  = new("Geist-Regular", {{ read_file("#{__DIR__}/fonts/Geist-Regular.ttf") }}.to_slice)
    SEMIBOLD = new("Geist-SemiBold", {{ read_file("#{__DIR__}/fonts/Geist-SemiBold.ttf") }}.to_slice)

    getter name : String
    getter file : Bytes
    # In thousandths of the font's size, as PDF files count.
    getter ascent : Int32
    getter descent : Int32
    getter box : Array(Int32)

    @units : Int32
    @wide_glyphs : Int32

    def initialize(@name, @file)
      @tables = {} of String => Int32
      @glyphs = {} of Int32 => Int32
      @units = @wide_glyphs = @ascent = @descent = 0
      @box = [] of Int32
      word(4).times { |index| @tables[String.new(@file[12 + index * 16, 4])] = long(20 + index * 16) }
      @units = word(@tables["head"] + 18)
      @box = Array.new(4) { |index| scaled(signed(@tables["head"] + 36 + index * 2)) }
      @ascent = scaled(signed(@tables["hhea"] + 4))
      @descent = scaled(signed(@tables["hhea"] + 6))
      @wide_glyphs = word(@tables["hhea"] + 34)
      read_letters(@tables["cmap"])
    end

    # A letter the font does not have is shown as a question mark.
    def glyph(letter : Char) : Int32
      @glyphs[letter.ord]? || @glyphs['?'.ord]
    end

    def width(glyph : Int32) : Int32
      scaled(word(@tables["hmtx"] + Math.min(glyph, @wide_glyphs - 1) * 4))
    end

    def width(text : String, size : Number) : Float64
      text.each_char.sum(0) { |letter| width(glyph(letter)) } * size / 1000
    end

    # Letters in ranges, each with a distance from the letter's number to its picture's (format 4).
    private def read_letters(start : Int32) : Nil
      table = start + long(start + 8)
      raise "#{@name} lists its letters in a way this cannot read" unless word(table) == 4
      ranges = word(table + 6) // 2
      ends, starts = table + 14, table + 16 + ranges * 2
      deltas, offsets = starts + ranges * 2, starts + ranges * 4
      ranges.times do |index|
        at = index * 2
        offset = word(offsets + at)
        (word(starts + at)..word(ends + at)).each do |letter|
          found = offset == 0 ? letter : word(offsets + at + offset + (letter - word(starts + at)) * 2) if letter < 0xFFFF
          @glyphs[letter] = (found + word(deltas + at)) & 0xFFFF if found && (offset == 0 || found != 0)
        end
      end
    end

    private def scaled(units : Int32) : Int32
      (units * 1000 / @units).round.to_i
    end

    private def word(at : Int32) : Int32
      IO::ByteFormat::BigEndian.decode(UInt16, @file[at, 2]).to_i
    end

    private def signed(at : Int32) : Int32
      IO::ByteFormat::BigEndian.decode(Int16, @file[at, 2]).to_i
    end

    private def long(at : Int32) : Int32
      IO::ByteFormat::BigEndian.decode(UInt32, @file[at, 4]).to_i
    end
  end
end
