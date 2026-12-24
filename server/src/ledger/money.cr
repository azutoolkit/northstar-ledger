module Northstar
  module Money
    # Browsers hold whole numbers exactly up to here, so no amount may be larger.
    MAX = 9_007_199_254_740_991_i64
    # The most one document or one line of a statement may be for: a hundred million, so no sum of them comes near `MAX`.
    MOST = 9_999_999_999_i64

    # `amount × part ÷ whole`, rounded half up. The product is taken in 128 bits, where it cannot overflow.
    def self.share(amount : Cents, part : Int, whole : Int) : Cents
      raise ArgumentError.new("A share needs a positive whole") if whole <= 0 || amount < 0 || part < 0
      ((amount.to_i128 * part * 2 + whole) // (whole.to_i128 * 2)).to_i64
    end

    # 123456 => "1,234.56"
    def self.format(amount : Cents) : String
      whole, rest = amount.abs.divmod(100)
      "#{"-" if amount < 0}#{whole.format}.#{rest.to_s.rjust(2, '0')}"
    end
  end
end
