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
end
