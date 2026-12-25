module Northstar
  # Decides once a day who should hear about what. Writing it down is all it does: each mail is a row of the outbox
  # whose key says what it is about, so nobody is told the same thing twice.
  class Reminders
    # Days after the due date. Each is sent once per invoice; a company that turns reminders on late starts at the last
    # one that applies, not with all of them.
    OVERDUE_AFTER = [30, 14, 3]
    # How long a bill may wait before its approvers hear about it.
    PATIENCE = 2.days

    def initialize(@books : Books)
    end

    def plan : Nil
      disagreements = Books::CheckService.problems(@books.org_id)
      Outbox::Log.error { "Organization #{@books.org_id}: #{disagreements.join("; ")}" } unless disagreements.empty?
      # This is no reminder, so it does not wait for reminders to be turned on.
      warn_owners(disagreements) unless disagreements.empty?
      warn_of_certificate
      return unless @books.policy.send_reminders
      remind_customers
      remind_approvers
    end

    # The step an invoice has reached: nil when it is not late enough, or nothing is owed.
    def self.overdue_step(invoice : Invoice, today : Day) : Int32?
      return unless invoice.state.issued? && invoice.due > 0
      late = (today - invoice.due_date).days
      OVERDUE_AFTER.find { |days| late >= days }
    end

    # Bills this person could decide on that have waited too long, the longest first.
    def self.waiting_for(person : Person, proposals : Array(Proposal), now : Time) : Array(Proposal)
      proposals.select { |proposal| now - proposal.received_at > PATIENCE && proposal.approvals.none? { |given| given.by == person.id } }
        .sort_by!(&.received_at)
    end

    private def remind_customers : Nil
      today = Dates.of(@books.now)
      reachable = @books.customers.select(&.email).map(&.id)
      @books.open_invoices.each do |invoice|
        next unless invoice.customer_id.in?(reachable) && (step = Reminders.overdue_step(invoice, today))
        send("reminder-#{invoice.id}-#{step}", {letter: "overdue", invoiceId: invoice.id, step: step})
      end
    end

    # Said again only when another bill has waited too long.
    private def remind_approvers : Nil
      pending = @books.pending_proposals
      @books.people.select(&.approver?).each do |person|
        next unless newest = Reminders.waiting_for(person, pending, @books.now).last?
        send("waiting-#{person.id}-#{newest.id}-r#{newest.revision}", {letter: "waiting", personId: person.id})
      end
    end

    private def warn_owners(problems : Array(String)) : Nil
      day = Dates::WIRE.format(@books.now)
      @books.people.select(&.owner?).each do |person|
        send("disagreement-#{person.id}-#{day}", {letter: "disagreement", personId: person.id, problems: problems.first(20)})
      end
    end

    # Once for each certificate.
    private def warn_of_certificate : Nil
      connection = @books.connection("netsuite")
      return unless connection && connection.live? && (ends_on = Exports::Trouble.certificate_end(@books, connection))
      @books.people.select(&.owner?).each do |person|
        send("certificate-#{person.id}-#{Dates::WIRE.format(ends_on)}", {letter: "certificate", personId: person.id})
      end
    end

    private def send(key : String, input) : Nil
      Outbox.add(@books.org_id, Mailing::KIND, key, input)
    end
  end
end
