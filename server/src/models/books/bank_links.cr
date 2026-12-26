module Northstar
  # Which line is which at a bank. A bank has a name for each line, and another one once it is connected again.
  class Books
    def bank_links(service : String, account_id : String, outside_ids : Array(String)) : Array(BankLink)
      Records::BankLink.among(org_id, outside_ids, :outside_id).where(service: service, account_id: account_id, live: true).all(as: BankLink)
    end

    def save_bank_link(service : String, account_id : String, link : BankLink) : Nil
      Records::BankLink.put(org_id, [{service: service, account_id: account_id, outside_id: link.outside_id, line_id: link.line_id, on_date: link.on, live: link.live}],
        by: [:service, :account_id, :outside_id], update: [:line_id, :on_date, :live])
    end

    # Lines of these days that this account has no line for, and that nobody took back. They came from a statement, or
    # from another connection.
    def lines_not_at(service : String, account_id : String, first : Day, last : Day) : Array(Linkable)
      Queries::BankLinks.lines_not_at(org_id, service, account_id, first, last)
    end

    # Lines of these days that a bank sent.
    def lines_from_banks(first : Day, last : Day) : Array(Linkable)
      Queries::BankLinks.lines_from_banks(org_id, first, last)
    end

    # Those of these lines that the bank took back.
    def taken_back(ids : Array(String)) : Array(Linkable)
      Queries::BankLinks.taken_back(org_id, ids)
    end

    # For lines that were added just now.
    def add_bank_links(service : String, account_id : String, links : Array(BankLink)) : Nil
      Queries::BankLinks.add(org_id, service, account_id, links) unless links.empty?
    end

    def first_line_on : Day?
      Records::BankLine.of(org_id).query.select(:on_date).order(on_date: :asc).limit(1).first(as: Time)
    end

    # The last day anything reached the books from a bank or a statement.
    def last_line_on : Day?
      Records::BankLine.of(org_id).query.select(:on_date).order(on_date: :desc).limit(1).first(as: Time)
    end
  end
end
