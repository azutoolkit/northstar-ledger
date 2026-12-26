require "azu/mail"

module Northstar
  # The mails, in plain text. Each is written from the books as they are now, or not at all when it no longer applies.
  class Letters
    # Where the interface is, for links.
    class_getter address : String { Azu::Env.fetch("NORTHSTAR_URL", "http://localhost:3000").rstrip('/') }

    MAX_NAME = 80

    def initialize(@books : Books)
    end

    def write(input : JSON::Any) : Azu::Mail::Message?
      case letter = input["letter"].as_s
      when "overdue"      then overdue(input["invoiceId"].as_s, input["step"].as_i)
      when "waiting"      then waiting(input["personId"].as_s)
      when "invoice"      then sent(input["mailId"].as_s)
      when "statement"    then statement(input["mailId"].as_s)
      when "link"         then link(input["personId"].as_s)
      when "reconnect"    then reconnect(input["personId"].as_s, input["service"].as_s)
      when "unpaid"       then unpaid(input["personId"].as_s, input["runId"].as_s, input["billId"].as_s)
      when "certificate"  then certificate(input["personId"].as_s)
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
      reply_to = answers_for(invoice).try(&.email)
      link = PrivateLinks.new(@books).link(SentDocument.of(invoice))
      message email, "Invoice #{invoice.called} from #{company} is #{late} days late", <<-TEXT, reply_to
        Hello #{customer.name},

        Invoice #{invoice.called} was due on #{long(invoice.due_date)}. #{Money.format(invoice.due)} US dollars are still open.#{"\n\nSee it online: #{link}" if link}

        If you have paid in the last few days, thank you, and please ignore this. If something about the invoice is not
        right, reply to this email.

        #{company}
        TEXT
    end

    # Somebody chose to send it, so it goes out also when it was paid meanwhile. A void invoice and a withdrawn request ask
    # for nothing any more.
    private def sent(mail_id : String) : Azu::Mail::Message?
      mail = @books.customer_mail(mail_id) || return
      document = @books.sent(mail.document) || return
      paper = Paper.of(@books, document)
      return if paper.state.void?
      InvoiceLetter.new(paper, PrivateLinks.new(@books).link(mail.document), mail, @books.logo).message(reply_to: person(mail.sent_by).try(&.email))
    end

    private def statement(mail_id : String) : Azu::Mail::Message?
      mail = @books.customer_mail(mail_id) || return
      customer_id, from, to = mail.customer_id, mail.from_date, mail.to_date
      return unless customer_id && from && to
      paper = StatementPaper.of(@books, Books::CustomerAccount.read(@books, customer_id, from, to))
      StatementLetter.new(paper, mail, @books.logo).message(reply_to: person(mail.sent_by).try(&.email))
    end

    # Whoever prepared the invoice, or an owner once they have left.
    private def answers_for(invoice : Invoice) : Person?
      here = @books.people.select { |person| person.kind == "human" && person.left_at.nil? }
      here.find { |person| person.id == invoice.prepared_by } || here.find(&.owner?)
    end

    private def waiting(person_id : String) : Azu::Mail::Message?
      return unless @books.policy.send_reminders
      person = person(person_id) || return
      email = person.email
      return unless email && person.approver?
      waiting = Reminders.waiting_for(person, @books.pending_proposals, @books.now)
      return if waiting.empty?
      names = @books.vendors.to_h { |vendor| {vendor.id, vendor.name} }
      list = waiting.first(10).map { |proposal| "- #{named(names[proposal.vendor_id]?)}, #{Money.format(proposal.amount)}, since #{long(proposal.received_at)}" }
      list << "- and #{waiting.size - 10} more" if waiting.size > 10
      message email, waiting.size == 1 ? "A bill is waiting for you" : "#{waiting.size} bills are waiting for you", <<-TEXT
        Hello #{person.name},

        These have waited more than two days at #{company}:

        #{list.join('\n')}

        #{Letters.address}/
        TEXT
    end

    # A vendor's name is whatever its bill says. In a mail of ours, one with a link in it would be somebody else's message.
    private def named(vendor : String?) : String
      Names.clean(vendor || "", MAX_NAME) || "a vendor whose name is not shown here"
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

    # Whoever connected it again meanwhile needs no mail.
    private def reconnect(person_id : String, service : String) : Azu::Mail::Message?
      person = person(person_id) || return
      email = person.email
      return unless email && person.owner? && person.left_at.nil?
      return unless @books.connection(service).try(&.status.broken?)
      name = Connections::NAMES[service]
      missing = case service
                when .in?(BankService::NAMES.keys)       then "its lines do not come into the books of #{company}."
                when .in?(AccountingService::NAMES.keys) then "no entries of #{company} go there. They follow once it is connected."
                else                                          "customers of #{company} cannot pay with it, and its payments do not come into the books."
                end
      message email, "#{name} needs to be connected again", <<-TEXT
        Hello #{person.name},

        #{name} does not let Northstar in any more. Until somebody connects it again, #{missing} Nothing is lost.

        #{Letters.address}/settings/connections#connections
        TEXT
    end

    # A payment through Plaid came back, or was never made. Nothing to say once the bill is paid another way.
    private def unpaid(person_id : String, run_id : String, bill_id : String) : Azu::Mail::Message?
      person = person(person_id) || return
      email = person.email
      return unless email && person.left_at.nil?
      run = @books.payment_run(run_id) || return
      item = run.items.find(&.bill_id.==(bill_id)) || return
      bill = @books.bill(bill_id)
      return if bill.nil? || bill.due == 0
      vendor = named(@books.vendor(item.vendor_id).try(&.name))
      happened = item.status.returned? ? "came back" : "was not made"
      message email, "A payment to #{vendor} #{happened}", <<-TEXT
        Hello #{person.name},

        The payment of #{Money.format(item.amount)} US dollars from #{company} to #{vendor} #{happened}, so the bill is still owed.
        The reason that was given: #{item.reason || "none"}

        See what to do next: #{Letters.address}/payments?payment=#{run.id}
        TEXT
    end

    # Whoever has brought a new one meanwhile needs no mail.
    private def certificate(person_id : String) : Azu::Mail::Message?
      person = person(person_id) || return
      email = person.email
      return unless email && person.owner? && person.left_at.nil?
      connection = @books.connection("netsuite")
      return unless connection && connection.live? && (ends_on = Exports::Trouble.certificate_end(@books, connection))
      message email, "The certificate for NetSuite ends on #{long(ends_on)}", <<-TEXT
        Hello #{person.name},

        Northstar shows NetSuite who it is with a certificate, and it ends on #{long(ends_on)}. After that, no entries of
        #{company} go there until there is a new one. Making it takes a few minutes:

        #{Letters.address}/settings/connections#connections
        TEXT
    end

    # The part of an address after `#` stays in the browser, out of every log on the way.
    private def link(person_id : String) : Azu::Mail::Message?
      person = Access.person(@books.org_id, person_id) || return
      email = person.email || return
      kind, token = Links.issue(@books.org_id, person_id)
      return invitation(person, email, token) if kind.invitation?
      message email, "Choose a new password", <<-TEXT
        Hello #{person.name},

        Somebody asked for a new password for your Northstar account at #{company}. Choose one here within an hour:

        #{Letters.address}/choose-password##{token}

        If it was not you, ignore this email. Your password stays as it is.
        TEXT
    end

    private def invitation(person : Person, email : String, token : String) : Azu::Mail::Message
      message email, "Join #{company} on Northstar", <<-TEXT
        Hello #{person.name},

        You have been invited to keep the books of #{company} on Northstar. Choose a password to begin:

        #{Letters.address}/choose-password##{token}

        The link works once, within seven days.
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
