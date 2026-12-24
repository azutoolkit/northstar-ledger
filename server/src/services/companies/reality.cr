require "../companies"

module Northstar
  # A sample company, which anybody can open, stays as it is.
  module Companies::Reality
    private def check_real(otherwise : String) : Nil
      Northstar.refuse("wrong_state", otherwise) if @books.organization.fixed_now
    end
  end
end
