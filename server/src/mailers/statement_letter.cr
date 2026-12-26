require "./customer_letter"

module Northstar
  # The mail a customer's statement goes out with.
  class StatementLetter
    include CustomerLetter

    def initialize(@paper : StatementPaper, @mail : CustomerMail, @logo : Bytes?)
    end

    private def pdf : Bytes
      StatementPdf.write(@paper, @logo)
    end

    private def owed : Cents
      @paper.statement.after
    end

    private def about : String
      "Owed on #{day(@paper.statement.to)}"
    end

    private def deposits : String?
      held = @paper.statement.deposits
      "#{dollars(held)} that you paid ahead is kept for you, and not taken off this." if held > 0
    end

    private def text : String
      [
        @mail.message || "Hello #{@paper.customer},\n\nhere is your statement from #{@paper.company}, #{@paper.days}. It is attached as a PDF.",
        "#{about}: #{dollars(owed)}.",
        deposits,
        (@paper.instructions if owed > 0),
        @paper.company,
      ].compact.join("\n\n")
    end

    private def body : String
      [
        paragraph(@mail.message || "Hello #{@paper.customer}, here is your statement, #{@paper.days}. It is attached as a PDF."),
        glance(@paper.title, owed, about),
        deposits.try { |deposits| paragraph(deposits) },
        (instructions if owed > 0),
      ].compact.join('\n')
    end
  end
end
