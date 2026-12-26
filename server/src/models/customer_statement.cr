module Northstar
  # What happened to one invoice on a day, as it changed what the customer owes. With `undone`, `kind` is what was taken back.
  value StatementLine, on : Day, kind : SourceType, undone : Bool?, invoice_id : String, number : String, due_date : Day, amount : Cents do
    # What each kind is called, and what taking it back is.
    KINDS = {
      SourceType::OPENING          => {"Invoice", "Invoice"},
      SourceType::INVOICE          => {"Invoice", "Invoice taken back"},
      SourceType::CUSTOMER_PAYMENT => {"Payment", "Payment taken back"},
      SourceType::CREDIT_NOTE      => {"Credit", "Credit taken back"},
      SourceType::WRITE_OFF        => {"Written off", "Expected again"},
      SourceType::DEPOSIT          => {"Deposit used", "Deposit given back"},
    }

    # "Payment, invoice 1008"
    def label : String
      did, taken = KINDS[kind]? || {"Correction", "Correction"}
      what = undone ? taken : did
      what == "Invoice" ? "Invoice #{number}" : "#{what}, invoice #{number}"
    end
  end

  # A customer's account from one day to another. `documents` is what was left of each invoice at the end of the last day,
  # and `deposits` what was paid ahead and not used by then.
  value CustomerStatement, customer_id : String, from : Day, to : Day, before : Cents, lines : Array(StatementLine), after : Cents,
    documents : Array(AgedDocument), deposits : Cents do
    # Nothing was owed, and nothing happened.
    def empty? : Bool
      before == 0 && lines.empty? && deposits == 0
    end

    # How much of what is left is how late, the parts that are nothing left out.
    def lateness : Array({String, Cents})
      AgedDocument::BUCKETS.map_with_index do |name, index|
        {index == 0 ? "Not due yet" : "#{name} days late", documents.sum(0_i64) { |document| document.bucket(to) == index ? document.left : 0_i64 }}
      end.reject(&.last.zero?)
    end
  end
end
