require "azu/env"
require "crypto/subtle"
require "openssl/cipher"
require "openssl/hmac"

module Northstar
  # Text the database may keep but not read. `purpose` is part of the seal: what was sealed for one person does not open
  # for another.
  module Sealed
    extend self

    class Broken < Exception
    end

    CIPHER   = "aes-256-cbc"
    IV_SIZE  = 16
    MAC_SIZE = 32

    def seal(text : String, purpose : String) : String
      cipher = OpenSSL::Cipher.new(CIPHER)
      cipher.encrypt
      cipher.key = key("encrypt")
      iv = cipher.random_iv
      sealed = IO::Memory.new
      sealed.write(iv)
      sealed.write(cipher.update(text))
      sealed.write(cipher.final)
      sealed.write(mac(sealed.to_slice, purpose))
      Base64.strict_encode(sealed)
    end

    def open(sealed : String, purpose : String) : String
      bytes = Base64.decode(sealed)
      raise Broken.new("Too short") if bytes.size <= IV_SIZE + MAC_SIZE
      body, given = bytes[0, bytes.size - MAC_SIZE], bytes[bytes.size - MAC_SIZE, MAC_SIZE]
      raise Broken.new("Sealed with another key or for another purpose") unless Crypto::Subtle.constant_time_compare(mac(body, purpose), given)
      cipher = OpenSSL::Cipher.new(CIPHER)
      cipher.decrypt
      cipher.key = key("encrypt")
      cipher.iv = body[0, IV_SIZE]
      text = IO::Memory.new
      text.write(cipher.update(body[IV_SIZE..]))
      text.write(cipher.final)
      text.to_s
    end

    private def mac(body : Bytes, purpose : String) : Bytes
      OpenSSL::HMAC.digest(:sha256, key("sign"), "#{purpose}\n#{Base64.strict_encode(body)}")
    end

    private def key(use : String) : Bytes
      OpenSSL::HMAC.digest(:sha256, Azu::Env.secret("NORTHSTAR_SECRET"), use)
    end
  end
end
