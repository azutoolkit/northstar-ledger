require "azu/mail"
require "./reminders"

module Northstar::Work
  # The mails, in plain text. Each is written from the books as they are now, or not at all when it no longer applies.
  class Letters
    # Where the interface is, for links.
    class_getter address : String { Azu::Env.fetch("NORTHSTAR_URL", "http://localhost:3000").rstrip('/') }

    def initialize(@books : Books)
    end

    def write(input : JSON::Any) : Azu::Mail::Message?
      case letter = input["letter"].as_s
      when "overdue"      then overdue(input["invoiceId"].as_s, input["step"].as_i)
      when "waiting"      then waiting(input["personId"].as_s)
      when "disagreement" then disagreement(input["personId"].as_s, input["problems"].as_a.map(&.as_s))
      else                     raise "Unknown letter: #{letter}"
      end
    end

    private def company : String
      @books.organization.name
    end

    # A later step says the same with the newer date, so an earlier one that is still unsent is dropped.
    private def overdue(invoice_id : String, step : Int32) : Azu::Mail::Message?
      return unless @books.policy.send_reminders
      return unless invoice = @books.invoice(invoice_id)
      return unless Reminders.overdue_step(invoice, Dates.of(@books.now)) == step
      customer = @books.customer(invoice.customer_id)
      return unless customer && (email = customer.email)
      late = (Dates.of(@books.now) - invoice.due_date).days
      reply_to = @books.people.find { |person| person.id == invoice.prepared_by }.try(&.email)
      message email, "Invoice #{invoice.number} from #{company} is #{late} days late", <<-TEXT, reply_to
        Hello #{customer.name},

        Invoice #{invoice.number} was due on #{long(invoice.due_date)}. #{Money.format(invoice.due)} US dollars are still open.

        If you have paid in the last few days, thank you, and please ignore this. If something about the invoice is not
        right, reply to this email.

        #{company}
        TEXT
    end

    private def waiting(person_id : String) : Azu::Mail::Message?
      return unless @books.policy.send_reminders
      person = person(person_id) || return
      email = person.email
      return unless email && person.approver?
      waiting = Reminders.waiting_for(person, @books.pending_proposals, @books.now)
      return if waiting.empty?
      names = @books.vendors.to_h { |vendor| {vendor.id, vendor.name} }
      list = waiting.first(10).map { |proposal| "- #{names[proposal.vendor_id]?}, #{Money.format(proposal.amount)}, since #{long(proposal.received_at)}" }
      list << "- and #{waiting.size - 10} more" if waiting.size > 10
      message email, waiting.size == 1 ? "A bill is waiting for you" : "#{waiting.size} bills are waiting for you", <<-TEXT
        Hello #{person.name},

        These have waited more than two days at #{company}:

        #{list.join('\n')}

        #{Letters.address}/
        TEXT
    end

    private def disagreement(person_id : String, problems : Array(String)) : Azu::Mail::Message?
      person = person(person_id) || return
      email = person.email
      return unless email && person.owner?
      message email, "The ledger and the documents of #{company} disagree", <<-TEXT
        Hello #{person.name},

        The daily check found this:

        #{problems.join('\n') { |problem| "- #{problem}" }}

        No month can be locked until it is resolved. This should not happen, so please pass it on to whoever runs
        Northstar for you.
        TEXT
    end

    private def person(id : String) : Person?
      @books.people.find { |person| person.id == id }
    end

    private def long(day : Time) : String
      day.to_s("%B %-d, %Y")
    end

    private def message(to : String, subject : String, text : String, reply_to : String? = nil) : Azu::Mail::Message
      Azu::Mail::Message.new(to: to, subject: subject, text: text, reply_to: reply_to)
    end
  end
end
