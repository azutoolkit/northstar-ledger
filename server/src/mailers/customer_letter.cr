require "azu/mail"
require "html"

module Northstar
  # A mail to a customer under the company's name and in its color, with a PDF. Whoever includes this has a `@paper`, the
  # `@mail` it goes out with and a `@logo`. Mail programs know little of today's HTML, so this is tables with their styles written on them.
  module CustomerLetter
    FONT  = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif"
    MUTED = "#5f5f68"

    private abstract def text : String
    # Between the company's name and the end.
    private abstract def body : String
    private abstract def pdf : Bytes

    def message(reply_to : String?) : Azu::Mail::Message
      letter = Azu::Mail::Message.new(to: @mail.email, from: from, reply_to: reply_to, subject: "#{@paper.title} from #{@paper.company}", text: text, html: html)
      letter.attach("#{@paper.file_name(/[^\p{L}\p{N}._-]+/)}.pdf", pdf, "application/pdf")
    end

    # The company's name, at the address this server sends from.
    private def from : Azu::Mail::Address?
      ours = Azu::Mail.config.from
      Azu::Mail::Address.new(ours.email, @paper.company) if ours
    end

    private def html : String
      <<-HTML
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>#{escape(@paper.title)}</title></head>
        <body style="margin:0;background:#f4f4f5;font:15px/1.55 #{FONT};color:#18181b">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border:1px solid #e4e4e7;border-top:4px solid #{@paper.color};border-radius:12px">
        <tr><td style="padding:32px">
        <p style="margin:0 0 24px;font-size:17px;font-weight:600">#{escape(@paper.company)}</p>
        #{body}
        </td></tr></table>
        <p style="max-width:520px;margin:16px 0 0;font-size:13px;color:#{MUTED}">#{escape([@paper.company, @paper.address].compact.join(", ").gsub('\n', ", "))}</p>
        </td></tr></table>
        </body></html>
        HTML
    end

    # What there is to know at a glance: what it is, how much, and a word on it.
    private def glance(title : String, amount : Cents, about : String) : String
      <<-HTML
        <p style="margin:0;color:#{MUTED}">#{escape(title)}</p>
        <p style="margin:0;font-size:32px;line-height:1.3;font-weight:600">#{dollars(amount)}</p>
        <p style="margin:0 0 24px;color:#{MUTED}">#{escape(about)}</p>
        HTML
    end

    private def paragraph(text : String) : String
      %(<p style="margin:0 0 24px">#{escape(text)}</p>)
    end

    private def instructions : String
      text = @paper.instructions || return ""
      %(<p style="margin:28px 0 4px;color:#{MUTED}">How to pay</p><p style="margin:0">#{escape(text)}</p>)
    end

    # "-$5.00" for what the company owes the customer.
    private def dollars(amount : Cents) : String
      "#{"-" if amount < 0}$#{Money.format(amount.abs)}"
    end

    private def day(day : Day) : String
      day.to_s("%B %-d, %Y")
    end

    private def escape(text : String) : String
      HTML.escape(text).gsub('\n', "<br>")
    end
  end
end
