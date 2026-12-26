module Northstar
  # What the bank says happened.
  class Books
    def bank_line(id : String) : BankLine?
      Records::BankLine.of(org_id).where(id: id).first(as: BankLine)
    end

    def add_bank_line(line : BankLine) : Nil
      Records::BankLine.add(
        org_id, id: line.id, on_date: line.on, amount_cents: line.amount, description: line.description,
        match: json(line.match), takes_back: line.takes_back, revision: line.revision,
      )
    end

    # The line that this one takes back, or the one that takes this back.
    def counterpart_of(line : BankLine) : BankLine?
      Records::BankLine.of(org_id).where("id = ? OR takes_back = ?", line.takes_back || "", line.id).first(as: BankLine)
    end

    def add_bank_lines(lines : Array(BankLine)) : Nil
      Records::BankLine.add_all(org_id, lines.map do |line|
        {id: line.id, on_date: line.on, amount_cents: line.amount, description: line.description, takes_back: line.takes_back, revision: line.revision}
      end)
    end

    def bank_lines_between(first : Day, last : Day) : Array(BankLine)
      Records::BankLine.of(org_id).where("on_date BETWEEN ? AND ?", first, last).all(as: BankLine)
    end

    # Lines nobody has touched, in the order they came. One whose match was undone is a person's to decide.
    def new_bank_lines(after : Int64, limit : Int32) : Array(PlacedRow)
      Records::BankLine.of(org_id).query.order(position: :asc).select(:position, :id).where(match: nil, revision: 1).where("position > ?", after).limit(limit).all(as: PlacedRow)
    end

    def save_bank_line(line : BankLine) : Nil
      Records::BankLine.change(org_id).where(id: line.id).set(match: json(line.match), revision: line.revision).commit
    end
  end
end
