require "crypto/bcrypt/password"
require "../ledger/refusal"

module Northstar
  module Passwords
    extend self

    SHORTEST = 12
    # bcrypt ignores what comes after.
    MOST_BYTES = 72
    # Each step up doubles the work. Specs use the least.
    class_property cost : Int32 = 12

    # Compared with when nobody has this email, so that takes as long as a wrong password does.
    private NOBODY = {} of Int32 => String

    def digest(password : String) : String
      Northstar.refuse("weak_password", "Use at least #{SHORTEST} characters.") if password.size < SHORTEST
      Northstar.refuse("weak_password", "This password is too long.") if password.bytesize > MOST_BYTES || password.includes?('\0')
      Crypto::Bcrypt::Password.create(password, cost: cost).to_s
    end

    def right?(password : String, digest : String?) : Bool
      return false if password.bytesize > MOST_BYTES || password.empty?
      known = digest || (NOBODY[cost] ||= Crypto::Bcrypt::Password.create(Random::Secure.hex(16), cost: cost).to_s)
      Crypto::Bcrypt::Password.new(known).verify(password) && !digest.nil?
    end
  end
end
