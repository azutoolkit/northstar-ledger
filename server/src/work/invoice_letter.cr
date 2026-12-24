require "azu/mail"
require "html"
require "./invoice_pdf"

module Northstar::Work
  # The mail an invoice goes out with: what it is about at a glance, a button to its page, and the PDF.
  # Mail programs know little of today's HTML, so this is tables with their styles written on them.
  class InvoiceLetter
    FONT  = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
    MUTED = "#5f5f68"

    def initialize(@paper : Paper, @link : String?, @mail : InvoiceMail, @logo : Bytes?)
    end

    def message(reply_to : String?) : Azu::Mail::Message
      letter = Azu::Mail::Message.new(to: @mail.email, from: from, reply_to: reply_to, subject: "Invoice #{@paper.number} from #{@paper.company}", text: text, html: html)
      letter.attach("invoice-#{@paper.number.gsub(/[^\p{L}\p{N}._-]+/, "-")}.pdf", InvoicePdf.write(@paper, @logo), "application/pdf")
    end

    # The company's name, at the address this server sends from.
    private def from : Azu::Mail::Address?
      ours = Azu::Mail.config.from
      Azu::Mail::Address.new(ours.email, @paper.company) if ours
    end

    private def standing : String
      return "#{@paper.standing}." if @paper.due == 0
      "$#{Money.format(@paper.due)} is due on #{day(@paper.due_date)}."
    end

    private def text : String
      [
        "Hello #{@paper.customer},",
        @mail.message || "Here is invoice #{@paper.number} from #{@paper.company}. It is attached as a PDF.",
        standing,
        @link.try { |link| "See it online: #{link}" },
        (@paper.instructions if @paper.due > 0),
        @paper.company,
      ].compact.join("\n\n")
    end

    private def html : String
      <<-HTML
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>#{escape("Invoice #{@paper.number}")}</title></head>
        <body style="margin:0;background:#f4f4f5;font:15px/1.55 #{FONT};color:#18181b">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e4e4e7;border-top:4px solid #{@paper.color};border-radius:12px">
        <tr><td style="padding:32px">
        <p style="margin:0 0 24px;font-size:17px;font-weight:600">#{escape(@paper.company)}</p>
        <p style="margin:0 0 24px">#{escape(@mail.message || "Hello #{@paper.customer}, here is invoice #{@paper.number}. It is also attached as a PDF.")}</p>
        <p style="margin:0;color:#{MUTED}">#{escape("Invoice #{@paper.number}")}</p>
        <p style="margin:0;font-size:32px;line-height:1.3;font-weight:600">$#{Money.format(@paper.due > 0 ? @paper.due : @paper.total)}</p>
        <p style="margin:0 0 24px;color:#{MUTED}">#{@paper.due > 0 ? "Due on #{day(@paper.due_date)}" : escape(@paper.standing)}</p>
        #{button}
        #{instructions}
        </td></tr></table>
        <p style="max-width:520px;margin:16px 0 0;font-size:13px;color:#{MUTED}">#{escape([@paper.company, @paper.address].compact.join(", ").gsub('\n', ", "))}</p>
        </td></tr></table>
        </body></html>
        HTML
    end

    private def button : String
      link = @link || return ""
      %(<table role="presentation" cellpadding="0" cellspacing="0"><tr><td style="background:#{@paper.color};border-radius:8px">) +
        %(<a href="#{escape(link)}" style="display:inline-block;padding:11px 22px;color:#ffffff;text-decoration:none;font-weight:600">See the invoice</a></td></tr></table>)
    end

    private def instructions : String
      text = @paper.instructions
      return "" if text.nil? || @paper.due == 0
      %(<p style="margin:28px 0 4px;color:#{MUTED}">How to pay</p><p style="margin:0">#{escape(text)}</p>)
    end

    private def day(day : Day) : String
      day.to_s("%B %-d, %Y")
    end

    private def escape(text : String) : String
      HTML.escape(text).gsub('\n', "<br>")
    end
  end
end
