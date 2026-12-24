require "digest/sha256"
require "../db/books"
require "./names"
require "./outcomes"

module Northstar
  # A picture as cameras and browsers write it. PDF files hold one as it is.
  record Jpeg, bytes : Bytes, width : Int32, height : Int32, gray : Bool do
    # The markers that say how large it is, whatever way it is coded. C4, C8 and CC mean something else.
    SIZES = (0xC0_u8..0xCF_u8).to_a - [0xC4_u8, 0xC8_u8, 0xCC_u8]

    def self.of(bytes : Bytes) : self?
      return unless bytes.size > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8
      at = 2
      while at + 9 < bytes.size && bytes[at] == 0xFF
        return sized(bytes, at) if bytes[at + 1].in?(SIZES)
        at += 2 + IO::ByteFormat::BigEndian.decode(UInt16, bytes[at + 2, 2])
      end
    end

    private def self.sized(bytes : Bytes, at : Int32) : self?
      height, width = {5, 7}.map { |offset| IO::ByteFormat::BigEndian.decode(UInt16, bytes[at + offset, 2]).to_i }
      new(bytes, width, height, bytes[at + 9] == 1) if width > 0 && height > 0 && bytes[at + 9].in?(1, 3)
    end
  end

  # What a company's invoices look like, and how to pay them. The interface has the same rules in `src/ledger/letterhead.ts`.
  class LetterheadDesk
    COLORS       = %w[#18181b #1d4ed8 #4338ca #6d28d9 #be185d #b91c1c #92400e #15803d #0f766e]
    ADDRESS      = {6, 300}
    INSTRUCTIONS = {8, 600}
    LARGEST_LOGO = 150_000
    WIDEST_LOGO  =   2_000

    # An address of a few lines, or nil when there is none.
    def self.address(text : String?) : String?
      address = Names.lines(text || "", *ADDRESS)
      Northstar.refuse("invalid_input", "An address has up to #{ADDRESS[0]} lines and #{ADDRESS[1]} characters.") unless address
      address.presence
    end

    def initialize(@books : Books, @actor_id : String)
    end

    # What is nil stays, and an empty text takes away what was there.
    def change(color : String?, address : String?, instructions : String?) : LetterheadChanged
      check_owner
      now = @books.letterhead
      Northstar.refuse("invalid_input", "Choose one of the colors.") if color && !COLORS.includes?(color)
      save now.copy_with(
        color: color || now.color,
        address: address ? LetterheadDesk.address(address) : now.address,
        instructions: instructions ? instructions(instructions) : now.instructions,
      )
    end

    def change_logo(picture : Bytes) : LetterheadChanged
      check_owner
      Northstar.refuse("invalid_input", "This picture is too large.") if picture.size > LARGEST_LOGO
      check_picture(picture) unless picture.empty?
      @books.save_logo(picture)
      # A new picture has a new address, so no browser goes on showing the old one.
      save @books.letterhead.copy_with(logo: picture.empty? ? nil : "/v1/logos/#{Digest::SHA256.hexdigest(picture)[0, 16]}")
    end

    private def check_picture(picture : Bytes) : Nil
      jpeg = Jpeg.of(picture)
      Northstar.refuse("invalid_input", "This is not a picture that can be used.") unless jpeg && {jpeg.width, jpeg.height}.max <= WIDEST_LOGO
    end

    private def instructions(text : String) : String?
      clean = Names.lines(text, *INSTRUCTIONS)
      Northstar.refuse("invalid_input", "Payment instructions have up to #{INSTRUCTIONS[0]} lines and #{INSTRUCTIONS[1]} characters.") unless clean
      clean.presence
    end

    # They say where money goes, so only an owner may change them.
    private def check_owner : Nil
      Northstar.refuse("not_allowed", "Only an owner can change this.") unless @books.owner?(@actor_id)
    end

    private def save(letterhead : Letterhead) : LetterheadChanged
      @books.change_letterhead(letterhead)
      LetterheadChanged.new(letterhead: letterhead)
    end
  end
end
