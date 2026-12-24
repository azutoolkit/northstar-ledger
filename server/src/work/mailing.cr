require "azu/mail"
require "./letters"

module Northstar::Work
  # Sends one mail. Whether it is still true is asked again just before: an invoice may have been paid since the mail
  # was planned. The company's books are not locked meanwhile, because a mail server may take its time.
  #
  # A mail server that took a mail while this process died is asked to take it again: a mail may arrive twice, but
  # none is lost.
  module Mailing
    extend self

    KIND = "mail"
    Log  = Outbox::Log

    def perform(item : Item) : Nil
      letter = Books.view(item.org_id) { |books| Letters.new(books).write(item.input) }
      return unless letter
      letter.deliver
    rescue Azu::Mail::InvalidAddress
      Log.warn { "Mail #{item.id} has no usable address" }
    rescue ex : Azu::Mail::DeliveryError
      raise ex if ex.retry?
      Log.warn { "Mail #{item.id} was refused for good: #{ex.message}" }
    end
  end
end
