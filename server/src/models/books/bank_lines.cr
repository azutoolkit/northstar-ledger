module Northstar
  # What the bank says happened.
  class Books
    def bank_line(id : String) : BankLine?
      rows(:bank_lines).where(id: id).first(as: BankLine)
    end

    def add_bank_line(line : BankLine) : Nil
      DATABASE.insert.into(:bank_lines).values(
        org_id: org_id, id: line.id, on_date: line.on, amount_cents: line.amount, description: line.description,
        match: json(line.match), takes_back: line.takes_back, revision: line.revision,
      ).commit
    end

    # The line that this one takes back, or the one that takes this back.
    def counterpart_of(line : BankLine) : BankLine?
      rows(:bank_lines).where("id = ? OR takes_back = ?", line.takes_back || "", line.id).first(as: BankLine)
    end

    def add_bank_lines(lines : Array(BankLine)) : Nil
      values = lines.map do |line|
        {
          :org_id => org_id, :id => line.id, :on_date => line.on, :amount_cents => line.amount,
          :description => line.description, :takes_back => line.takes_back, :revision => line.revision,
        } of Symbol => DB::Any
      end
      DATABASE.insert.into(:bank_lines).values(values).commit unless values.empty?
    end

    def bank_lines_between(first : Day, last : Day) : Array(BankLine)
      rows(:bank_lines).where("on_date BETWEEN ? AND ?", first, last).all(as: BankLine)
    end

    # Lines nobody has touched, in the order they came. One whose match was undone is a person's to decide.
    def new_bank_lines(after : Int64, limit : Int32) : Array(PlacedRow)
      ordered(:bank_lines).select(:position, :id).where(match: nil, revision: 1).where("position > ?", after).limit(limit).all(as: PlacedRow)
    end

    def save_bank_line(line : BankLine) : Nil
      update(:bank_lines, line.id).set(match: json(line.match), revision: line.revision).commit
    end

    # Finds the newest line with these words, going this way, that went straight to an account.
    def self.habit(words : String, inward : String) : String
      <<-SQL
        SELECT id FROM bank_lines WHERE org_id = $1 AND match #>> '{how,kind}' = 'account'
          AND md5(plain_words(description)) = md5(#{words}) AND (amount_cents > 0) = #{inward}
        ORDER BY on_date DESC, id COLLATE "C" DESC LIMIT 1
        SQL
    end
  end
end
