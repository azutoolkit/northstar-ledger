require "./refusal"

module Northstar
  # Names and numbers as other people write them. `src/ledger/names.ts` in the interface has the same rules.
  module Names
    extend self

    # What a mail program would turn into a link: "evil.example", and not "J.P. Morgan".
    LINK = /\/|[^\s.]\.\p{L}{2,}/

    NOT_IN_A_NUMBER = /[\x{01}-\x{2f}\x{3a}-\x{40}\x{5b}-\x{60}\x{7b}-\x{bf}\x{2000}-\x{206f}\x{3000}]+/

    FORMS = {
      "inc" => "inc", "incorporated" => "inc", "llc" => "llc", "llp" => "llp", "ltd" => "ltd", "limited" => "ltd",
      "corp" => "corp", "corporation" => "corp", "co" => "co", "company" => "co",
    }

    # What a company is called, and whether it is an Inc, an LLC and the like. "Meridian Supply" and "MERIDIAN SUPPLY,
    # INC." share a base.
    record Company, base : String, form : String do
      def self.of(name : String) : self
        words = name.unicode_normalize(:nfkc).downcase.split(/[^\p{L}\p{M}\p{N}]+/, remove_empty: true)
        base = words.reject { |word| FORMS.has_key?(word) }
        return new(words.join(' ').presence || name.strip, "") if base.empty?
        new(base.join(' '), words.compact_map { |word| FORMS[word]? }.join(' '))
      end

      # Nothing differs but what kind of company they are.
      def differs_in_form?(other : self) : Bool
        base == other.base && form != other.form
      end
    end

    # Finds a company in a list by name. "Meridian Supply" and "MERIDIAN SUPPLY, INC." are one. An Inc and an LLC of one name
    # are two, and a name without either that fits both is a third.
    class Directory(T)
      def initialize
        @known = Hash(String, Array({Company, T})).new { |known, base| known[base] = [] of {Company, T} }
      end

      def add(name : String, entry : T) : T
        company = Company.of(name)
        @known[company.base] << {company, entry}
        entry
      end

      def find(name : String) : T?
        wanted = Company.of(name)
        return unless known = @known[wanted.base]?
        exact = known.find { |found, _| found.form == wanted.form }
        return exact[1] if exact
        close = known.select { |found, _| found.form.empty? || wanted.form.empty? }
        close.first[1] if close.size == 1
      end
    end

    def plain(text : String) : String
      text.scrub.gsub(/[\p{C}\p{Z}]+/, " ").strip
    end

    # The name in plain characters, or nil for one that is empty, too long or looks like a link.
    def clean(text : String, longest : Int32) : String?
      name = plain(text)
      name unless name.empty? || name.size > longest || name.matches?(LINK)
    end

    # One line of up to so many characters, or nil.
    def line(text : String, longest : Int32) : String?
      line = plain(text)
      line unless line.empty? || line.size > longest
    end

    # A few lines, like an address: each made plain, without empty ones. Nil when it is more than there is room for.
    def lines(text : String, most : Int32, longest : Int32) : String?
      lines = text.split(/\r\n|\r|\n/).map { |line| plain(line) }.reject(&.empty?)
      clean = lines.join('\n')
      clean unless lines.size > most || clean.size > longest
    end

    # "INV-2041" and "inv 2041" are one number. PostgreSQL's `plain_number` leaves out the same characters.
    def number(text : String) : String
      text.downcase.gsub(NOT_IN_A_NUMBER, "")
    end
  end
end
