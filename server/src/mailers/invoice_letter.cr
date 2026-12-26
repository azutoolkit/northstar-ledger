require "./customer_letter"

module Northstar
  # The mail an invoice or a deposit request goes out with: what it is about at a glance, a button to its page, and the PDF.
  class InvoiceLetter
    include CustomerLetter

    def initialize(@paper : Paper, @link : String?, @mail : CustomerMail, @logo : Bytes?)
    end

    private def pdf : Bytes
      InvoicePdf.write(@paper, @logo)
    end

    private def standing : String
      return "#{@paper.standing}." if @paper.due == 0
      "$#{Money.format(@paper.due)} is #{@paper.request ? "to be paid by" : "due on"} #{day(@paper.due_date)}."
    end

    private def called : String
      @paper.title.downcase(:fold)
    end

    private def text : String
      [
        @mail.message || "Hello #{@paper.customer},\n\nhere is #{called} from #{@paper.company}. It is attached as a PDF.",
        standing,
        @paper.note,
        @link.try { |link| "See it online: #{link}" },
        (@paper.instructions if @paper.due > 0),
        @paper.company,
      ].compact.join("\n\n")
    end

    private def body : String
      due = @paper.due
      [
        paragraph(@mail.message || "Hello #{@paper.customer}, here is #{called}. It is also attached as a PDF."),
        glance(@paper.title, due > 0 ? due : @paper.total, due > 0 ? "#{@paper.request ? "To be paid by" : "Due on"} #{day(@paper.due_date)}" : @paper.standing),
        @paper.note.try { |note| paragraph(note) },
        button,
        (instructions if due > 0),
      ].compact.join('\n')
    end

    private def button : String
      link = @link || return ""
      %(<table role="presentation" cellpadding="0" cellspacing="0"><tr><td style="background:#{@paper.color};border-radius:8px">) +
        %(<a href="#{escape(link)}" style="display:inline-block;padding:11px 22px;color:#ffffff;text-decoration:none;font-weight:600">See the #{@paper.request ? "request" : "invoice"}</a></td></tr></table>)
    end
  end
end
