require "../db/books"

module Northstar
  # Money that leaves the books with no bill and no second person behind it is for an owner, once it passes the
  # two-person limit.
  module OwnersLimit
    def self.check(books : Books, actor_id : String, amount : Cents) : Nil
      limit = books.policy.dual_approval_above
      return if amount <= limit || books.owner?(actor_id)
      Northstar.refuse("not_allowed", "Above #{Money.format(limit)}, only an owner may do this.")
    end
  end
end
