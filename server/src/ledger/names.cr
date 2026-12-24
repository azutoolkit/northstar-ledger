require "./refusal"

module Northstar
  # Names somebody typed. They are printed in mails and lists, so each is one short line.
  module Names
    extend self

    # What a mail program would turn into a link: "evil.example", and not "J.P. Morgan".
    LINK = /\/|[^\s.]\.\p{L}{2,}/

    def plain(text : String) : String
      text.scrub.gsub(/[\p{C}\p{Z}]+/, " ").strip
    end

    # The name in plain characters, or nil for one that is empty, too long or looks like a link.
    def clean(text : String, longest : Int32) : String?
      name = plain(text)
      name unless name.empty? || name.size > longest || name.matches?(LINK)
    end
  end
end
