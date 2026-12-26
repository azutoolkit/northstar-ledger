module Northstar
  # Which account there seems to be ours. Only a person decides, so this may be wrong, and says nothing rather than guess.
  module Exports::Suggestions
    extend self

    # Other names for ours, in plain words.
    ALSO = {
      "1010" => ["checking", "business checking", "bank account", "cash and cash equivalents"],
      "1025" => ["allowance for doubtful accounts", "allowance for bad debts", "allowance for uncollectible accounts"],
      "1040" => ["inventory asset", "stock on hand"],
      "1050" => ["prepayments", "prepaid expense", "other prepaid expenses"],
      "1510" => ["machinery and equipment", "office equipment", "furniture and equipment", "equipment at cost"],
      "1520" => ["less accumulated depreciation", "accumulated depreciation on equipment", "less accumulated depreciation on office equipment"],
      "2030" => ["credit card", "credit card payable"],
      "2100" => ["sales tax", "sales tax to pay"],
      "2200" => ["payroll liability", "wages payable", "payroll clearing"],
      "2300" => ["customer deposit", "customer prepayments", "unearned revenue", "deferred revenue"],
      "2500" => ["loan", "loans payable", "long term debt", "notes payable"],
      "3010" => ["owner equity", "owners capital", "owner s equity", "owner investments", "owners contribution", "opening balance equity"],
      "4010" => ["sales", "revenue", "sales of product income", "income"],
      "4020" => ["returns and allowances", "sales returns and allowances", "refunds"],
      "5010" => ["software and apps", "software expense", "subscriptions", "dues and subscriptions"],
      "5020" => ["rent expense", "rent or lease", "building and property rent"],
      "5030" => ["merchant account fees", "credit card processing fees", "payment processing fees"],
      "5040" => ["professional fees", "legal and professional fees", "legal and professional services", "consulting and accounting"],
      "5050" => ["office supplies", "office expenses", "office supplies and software", "office general administrative expenses"],
      "5060" => ["utilities expense", "light power heating"],
      "5070" => ["advertising and marketing", "advertising", "marketing expense"],
      "5080" => ["repairs", "repair and maintenance", "repairs maintenance"],
      "5090" => ["freight and delivery", "shipping freight and delivery", "shipping", "freight courier"],
      "5100" => ["bank charges", "bank charges and fees", "bank service charges", "bank fees and service charges"],
    }

    def for(account : Account, choices : Array(OutsideAccount)) : OutsideAccount?
      fitting = choices.select(&.fits?(account))
      names = [Connections::AccountingProvider.name(account), account.name] + ALSO.fetch(account.code, [] of String)
      names.each { |name| named(fitting, name).try { |found| return found } }
      nil
    end

    # Nothing when two have the name: which one is meant only a person knows. Under another account, only the last part counts.
    private def named(choices : Array(OutsideAccount), name : String) : OutsideAccount?
      wanted = plain(name)
      return if wanted.empty?
      found = choices.select { |choice| wanted.in?(plain(choice.name), plain(choice.name.split(':').last)) }
      found.first if found.size == 1
    end

    private def plain(name : String) : String
      name.downcase.gsub("&", " and ").gsub(/[^\p{L}\p{M}\p{N}]+/, " ").strip
    end
  end
end
