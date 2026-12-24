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
      aside { create(password) }
    end

    def right?(password : String, digest : String?) : Bool
      return false if password.bytesize > MOST_BYTES || password.empty?
      known = digest || (NOBODY[cost] ||= aside { create(Random::Secure.hex(16)) })
      aside { Crypto::Bcrypt::Password.new(known).verify(password) } && !digest.nil?
    end

    # Hashing is slow on purpose and never pauses. On threads of its own it holds up nobody else's request.
    private THREADS = Fiber::ExecutionContext::Parallel.new("passwords", 2)

    private def aside(&work : -> T) : T forall T
      done = Channel(T | Exception).new(1)
      THREADS.spawn do
        done.send(work.call)
      rescue ex
        done.send(ex)
      end
      answer = done.receive
      answer.is_a?(Exception) ? raise(answer) : answer
    end

    private def create(password : String) : String
      Crypto::Bcrypt::Password.create(password, cost: cost).to_s
    end
  end
end
