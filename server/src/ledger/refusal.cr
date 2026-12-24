module Northstar
  # The ledger looked at the request and said no. Nothing was changed.
  class Refusal < Exception
    getter code : String

    def initialize(@code : String, message : String)
      super(message)
    end
  end

  def self.refuse(code : String, message : String) : NoReturn
    raise Refusal.new(code, message)
  end
end
