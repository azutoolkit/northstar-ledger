module Northstar
  # How an entry is known in the other software. Entries that are there already carry these, so none of them may ever change.
  record ExportMark, export_id : String, number : Int64, round : Int32 do
    # For people.
    def short : String
      "NS-#{number}"
    end

    # The same number exists in the books of others, so what is looked for has the export in it, too.
    def long : String
      "northstar-#{export_id}-#{number}"
    end

    # A service that hears the same request twice answers as it did the first time. After a no, it is another request.
    def request : String
      "#{long}-#{round}"
    end
  end
end
