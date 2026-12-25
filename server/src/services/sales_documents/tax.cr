module Northstar
  # Sales tax is on or off here, at the company's own rate. This says which, and how the file differs.
  class SalesDocuments::Tax
    # `bps` is what a draft charges. `note` goes onto the draft, and `concern` beside the file.
    getter bps : Int32
    getter note : String?
    getter concern : String?

    def self.of(facts : SalesFacts, policy : Policy) : self
      ours = policy.sales_tax_bps
      unless facts.taxed
        silent = "The file says nothing of sales tax, so the drafts charge none. You can switch it on in each." if ours > 0
        return new(0, nil, silent)
      end
      return new(0, *twice("The file charges sales tax, and this company has no rate for it, so it is left out.")) if ours == 0
      theirs = facts.tax_bps
      return new(ours, nil, nil) if theirs == ours || (theirs.nil? && same_rate?(facts, ours))
      said = theirs ? "#{Paper.percent(theirs)} sales tax" : "#{Money.format(facts.tax || 0_i64)} of sales tax#{", which is another rate" if facts.price}"
      new(ours, *twice("The file charges #{said}. Here it is #{Paper.percent(ours)}."))
    end

    # A file that rounds the tax of each item may be a cent or two off.
    private def self.same_rate?(facts : SalesFacts, ours : Int32) : Bool
      price, tax = facts.price, facts.tax
      !price.nil? && !tax.nil? && (tax - Money.share(price, ours, 10_000)).abs <= 2
    end

    private def self.twice(text : String) : {String, String}
      {text, text}
    end

    def initialize(@bps, @note, @concern)
    end
  end
end
