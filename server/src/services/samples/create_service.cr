module Northstar
  # The made-up company the interface shows. Every visitor gets a copy of their own, so nobody's changes reach anybody
  # else, and starting over means a new copy: posted entries are never deleted, not even here.
  class Samples::CreateService
    # Written by `src/data/server-fixtures.test.ts` from the interface's own sample.
    BOOKS = {{ read_file("#{__DIR__}/../../db/sample_books.json") }}

    NOW = Time.utc(2026, 12, 24, 14, 20)

    # `src/data/sample-file.ts` has the same. No bank has this number.
    BANK_FILE = BankFileSettings.new(
      bank_name: "Sample Bank", routing: "123456780", origin_id: "123456780", company_id: "1234567890", company_name: "Sample Company", balanced_by: nil,
    )

    def call(snapshot : Snapshot = Snapshot.from_json(BOOKS)) : Int64
      DATABASE.transaction do
        org_id = add_organization(snapshot)
        books = Books.view(org_id, &.itself)
        add_parties(books, snapshot)
        # The history was posted while its months were open.
        snapshot.periods.each { |period| add_period(org_id, period) }
        snapshot.journal.each { |entry| books.add_entry(entry) }
        add_vendor_accounts(books, snapshot)
        add_documents(books, snapshot)
        lock_periods(org_id, snapshot.periods)
        org_id
      end || raise "The sample company could not be created"
    end

    private def add_organization(snapshot : Snapshot) : Int64
      policy = snapshot.policy
      opening = snapshot.bank_balance - snapshot.bank_lines.sum(&.amount)
      DATABASE.insert.into(:organizations).values(
        name: snapshot.company, auto_limit_cents: policy.auto_limit, min_confidence: policy.min_confidence,
        dual_approval_above_cents: policy.dual_approval_above, sales_tax_bps: policy.sales_tax_bps,
        bank_opening_cents: opening, bank_balance_cents: opening, fixed_now: NOW, auto_post: policy.auto_post,
        auto_match: policy.auto_match, send_reminders: policy.send_reminders,
        color: snapshot.letterhead.color, address: snapshot.letterhead.address, instructions: snapshot.letterhead.instructions,
      ).last_insert_id
    end

    private def add_parties(books : Books, snapshot : Snapshot) : Nil
      org_id = books.org_id
      Companies.add_chart(org_id, snapshot.accounts)
      snapshot.people.each do |person|
        DATABASE.insert.into(:people).values(org_id: org_id, id: person.id, name: person.name, role: person.role, kind: person.kind, access: person.access.try(&.to_s)).commit
      end
      snapshot.vendors.each do |vendor|
        books.add_vendor(vendor)
      end
      snapshot.customers.each do |customer|
        DATABASE.insert.into(:customers).values(org_id: org_id, id: customer.id, name: customer.name, terms_days: customer.terms_days, address: customer.address).commit
      end
    end

    # Numbers no bank has given anybody.
    private def add_vendor_accounts(books : Books, snapshot : Snapshot) : Nil
      snapshot.vendor_accounts.each do |account|
        books.add_vendor_account(account, BankAccount.new(routing: "123456780", number: "55500#{account.last4}", kind: account.kind))
      end
    end

    # As it was prepared, then as it is.
    private def add_payment_run(books : Books, run : PaymentRun) : Nil
      books.add_payment_run(run)
      run.releases.each { |release| books.add_release(run.id, release) }
      books.save_payment_run(run)
    end

    private def add_bill_payment(books : Books, payment : BillPayment, journal : Array(JournalEntry)) : Nil
      books.add_bill_payment(payment)
      return unless line = payment.returned_line_id
      journal.reverse.find { |entry| entry.source.type.settlement? && entry.source.id == line }.try { |entry| books.add_return(payment.id, entry) }
    end

    private def add_vendor_credit(books : Books, credit : VendorCredit) : Nil
      books.add_vendor_credit(credit)
      credit.uses.each { |use| books.add_credit_use(credit.id, use) }
      credit.refunds.each { |refund| books.add_credit_refund(credit.id, refund) }
    end

    private def add_deposit(books : Books, deposit : Deposit) : Nil
      books.add_deposit(deposit)
      deposit.uses.each { |use| books.add_deposit_use(deposit.id, use) }
      deposit.refunds.each { |refund| books.add_deposit_refund(deposit.id, refund) }
    end

    private def add_period(org_id : Int64, period : Period) : Nil
      DATABASE.insert.into(:accounting_periods)
        .values(org_id: org_id, start_date: period.start, end_date: period.end, status: PeriodStatus::OPEN.to_s).commit
    end

    private def lock_periods(org_id : Int64, periods : Array(Period)) : Nil
      periods.select(&.status.locked?).each do |period|
        DATABASE.update.table(:accounting_periods).set(status: PeriodStatus::LOCKED.to_s).where(org_id: org_id, start_date: period.start).commit
      end
    end

    private def add_documents(books : Books, snapshot : Snapshot) : Nil
      snapshot.bank_lines.each { |line| books.add_bank_line(line) }
      snapshot.bills.each { |bill| books.add_bill(bill) }
      snapshot.proposals.each { |proposal| books.add_proposal(proposal) }
      snapshot.vendor_credits.each { |credit| add_vendor_credit(books, credit) }
      snapshot.card_batches.each { |batch| books.add_card_batch(batch) }
      snapshot.bill_payments.each { |payment| add_bill_payment(books, payment, snapshot.journal) }
      snapshot.sweeps.each { |sweep| books.add_sweep(sweep) }
      books.save_bank_file_settings(BANK_FILE, by: snapshot.people.find!(&.owner?).id) if snapshot.ways.includes?(PaymentWay::FILE.to_s)
      snapshot.payment_runs.each { |run| add_payment_run(books, run) }
      # A made-up one is known outside by the id it has here.
      snapshot.payouts.each { |payout| books.add_payout(payout, outside_id: payout.id, account_id: "sample") }
      snapshot.repeating.each { |repeating| books.add_repeating_invoice(repeating) }
      snapshot.invoices.each do |invoice|
        books.add_invoice(invoice)
        invoice.payments.each { |payment| books.add_payment(invoice.id, payment, outside_id: payment.service && payment.id) }
        invoice.credits.each { |note| books.add_credit_note(invoice.id, note) }
      end
      # A deposit names what brought it, a request the deposit that paid it, and a movement both.
      snapshot.movements.each { |movement| books.add_movement(movement.copy_with(deposit_id: nil, request_id: nil), outside_id: movement.id) }
      snapshot.deposits.each { |deposit| add_deposit(books, deposit) }
      snapshot.deposit_requests.each { |request| books.add_deposit_request(request) }
      snapshot.movements.select { |movement| movement.deposit_id || movement.request_id }.each { |movement| books.save_movement(movement) }
    end
  end
end
