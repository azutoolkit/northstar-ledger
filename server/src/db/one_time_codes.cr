require "openssl/hmac"

module Northstar
  # The six digits an authenticator app shows (RFC 6238, with what every app assumes: SHA-1, 30 seconds).
  module OneTimeCodes
    extend self

    PERIOD   = 30
    ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    # A phone's clock may be a step off either way.
    DRIFT = -1..1

    # 160 bits in Base32, as apps want them.
    def new_secret : String
      Random::Secure.random_bytes(32).join { |byte| ALPHABET[byte & 31] }
    end

    def step_at(time : Time) : Int64
      time.to_unix // PERIOD
    end

    # The step a code belongs to. It must be later than `after`, the last one used.
    def step_of(code : String, secret : String, after : Int64, now : Time) : Int64?
      key = decode(secret)
      DRIFT.each do |drift|
        step = step_at(now) + drift
        return step if step > after && Crypto::Subtle.constant_time_compare(code_for(key, step), code)
      end
    end

    def code_for(key : Bytes, step : Int64) : String
      message = Bytes.new(8)
      IO::ByteFormat::BigEndian.encode(step, message)
      digest = OpenSSL::HMAC.digest(:sha1, key, message)
      number = IO::ByteFormat::BigEndian.decode(UInt32, digest[digest[19] & 15, 4]) & 0x7fff_ffff
      (number % 1_000_000).to_s.rjust(6, '0')
    end

    def decode(secret : String) : Bytes
      bits, held = 0_u32, 0
      bytes = IO::Memory.new
      secret.each_char do |char|
        bits = (bits << 5) | (ALPHABET.index(char) || raise ArgumentError.new("Not Base32")).to_u32
        held += 5
        next if held < 8
        held -= 8
        bytes.write_byte((bits >> held).to_u8!)
        bits &= (1_u32 << held) - 1
      end
      bytes.to_slice
    end

    # What an app reads from a QR code or a link.
    def address(secret : String, email : String) : String
      "otpauth://totp/#{URI.encode_path_segment("Northstar:#{email}")}?secret=#{secret}&issuer=Northstar"
    end
  end
end
