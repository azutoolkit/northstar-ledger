require "azu/mail"

module Northstar
  # Sends one mail. Whether it is still true is asked again just before: an invoice may have been paid since the mail
  # was planned. The company's books are not locked meanwhile, because a mail server may take its time.
  #
  # A mail server that took a mail while this process died is asked to take it again: a mail may arrive twice, but
  # none is lost.
  module Mailing
    extend self

    KIND = "mail"
    Log  = Outbox::Log

    def perform(item : WorkItem) : Nil
      letter = Books.view(item.org_id) { |books| Letters.new(books).write(item.input) }
      return settle(item, "REFUSED") unless letter
      letter.deliver
      settle(item, "SENT")
    rescue Azu::Mail::InvalidAddress
      settle(item, "REFUSED")
      Log.warn { "Mail #{item.id} has no usable address" }
    rescue ex : Azu::Mail::DeliveryError
      raise ex if ex.retry?
      settle(item, "REFUSED")
      Log.warn { "Mail #{item.id} was refused for good: #{ex.message}" }
    end

    # Whoever sent an invoice or a deposit request sees what became of it.
    private def settle(item : WorkItem, status : String) : Nil
      mail_id = item.input["mailId"]?.try(&.as_s) || return
      DATABASE.update.table(:customer_mails).set(status: status).where(org_id: item.org_id, id: mail_id).commit
    end
  end
end
