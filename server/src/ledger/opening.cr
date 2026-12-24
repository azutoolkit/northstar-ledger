require "./company"
require "./journal_poster"
require "./names"

module Northstar
  # What a company brings along from the books it kept before: one entry on the first day of its first month here, with
  # the invoices and bills that were open then.
  class Opening
    MOST_DOCUMENTS = 1_000
    MOST_MONTHS    =    12
    # Banks and accounts may hold more than one document is ever for.
    MOST_BALANCE = 999_999_999_999_i64
    LONGEST_NAME =                 200
    LONGEST_TEXT =                  64
    OLDEST       = Time.utc(2000, 1, 1)
    USUAL_TERMS  = 30

    def initialize(@books : Books, @actor_id : String, @now : Time)
      @journal = JournalPoster.new(@books, @actor_id, @now)
    end

    def state : OpeningState
      entry = @books.opening
      OpeningState.new(
        entry: entry, kept: entry.try { |posted| kept(posted) },
        months: entry ? [] of String : months.map { |start| Dates::WIRE.format(start) },
        next_invoice: (@books.last_invoice_number || Invoices::FinalizeService::FIRST_NUMBER - 1) + 1,
      )
    end

    def post(given : OpeningBalances) : OpeningState
      refuse("Opening balances are in the books already. Take them back first.", "already_decided") if @books.opening
      check_month(given.start)
      check_documents(given)
      lines = lines(given)
      check_balance(lines)
      @books.start_with(given.start)
      entry = @journal.post EntryDraft.new(
        posting_date: given.start, source: Source.new(type: SourceType::OPENING, id: "opening"), description: "Opening balances",
        lines: lines, idempotency_key: "opening-#{@books.last_entry_number + 1}",
      )
      @books.bring_forward(given.bank, before(given.next_invoice))
      add_invoices(given.invoices, entry)
      add_bills(given.bills, entry)
      state
    end

    # Undoes all of it on its own day, as if it had never been.
    def take_back : OpeningState
      entry = @books.opening || refuse("There are no opening balances to take back.", "not_found")
      reason = kept(entry)
      refuse(reason, "wrong_state") if reason
      @journal.reverse(entry, entry.source.id, on: entry.posting_date)
      @books.invoices_of(entry).each { |invoice| @books.save_invoice(invoice.copy_with(state: InvoiceState::VOID, revision: invoice.revision + 1)) }
      @books.bills_of(entry).each { |bill| @books.void_bill(bill) }
      @books.bring_forward(0_i64, 0)
      state
    end

    # Why these stay, or nil while they can still be taken back.
    private def kept(entry : JournalEntry) : String?
      period = @books.periods.find { |candidate| candidate.start <= entry.posting_date <= candidate.end }
      return "#{entry.posting_date.to_s("%B %Y")} is locked." unless period && period.status.open?
      invoice = @books.invoices_of(entry).find { |candidate| !candidate.state.issued? || candidate.due != candidate.total }
      return "Invoice #{invoice.called} has been paid or credited since. Take that back first." if invoice
      bill = @books.bills_of(entry).find { |candidate| candidate.due != candidate.amount }
      "Bill #{bill.number} has been paid since. Take that back first." if bill
    end

    # --- Which month the books may start with, the newest first

    private def months : Array(Day)
      this_month = @now.at_beginning_of_month
      first_day = @books.first_day
      locked = @books.periods.reverse_each.find(&.status.locked?)
      (0..MOST_MONTHS).map { |back| this_month.shift(months: -back) }
        .select { |start| (first_day.nil? || start <= first_day) && (locked.nil? || start > locked.end) }
    end

    private def check_month(start : Day) : Nil
      return if months.includes?(start)
      refuse("The books cannot start with #{start.to_s("%B %-d, %Y")}. Choose the first day of a month, up to #{MOST_MONTHS} months back, with nothing dated before it and not locked.")
    end

    # --- What was typed

    private def check_documents(given : OpeningBalances) : Nil
      refuse("Bring at most #{MOST_DOCUMENTS.format} invoices and #{MOST_DOCUMENTS.format} bills.") if {given.invoices.size, given.bills.size}.max > MOST_DOCUMENTS
      given.invoices.each do |invoice|
        check_document("Invoice", invoice.number, invoice.customer, invoice.issue_date, invoice.due_date, invoice.due, given.start)
        email = invoice.email
        refuse("Invoice #{shown(invoice.number)}: this is not an email address.") if email && !CompanyDesk.email?(email.strip)
      end
      given.bills.each { |bill| check_document("Bill", bill.number, bill.vendor, bill.bill_date, bill.due_date, bill.due, given.start) }
      check_twice("Invoice", given.invoices.map { |invoice| {invoice.customer, invoice.number} })
      check_twice("Bill", given.bills.map { |bill| {bill.vendor, bill.number} })
    end

    private def check_document(what : String, number : String, party : String, issued : Day, due_date : Day, due : Cents, start : Day) : Nil
      refuse("Every #{what.downcase} needs its number, up to #{LONGEST_TEXT} characters.") unless Names.plain(number).size.in?(1..LONGEST_TEXT)
      named = "#{what} #{shown(number)}"
      refuse("#{named}: give the name, up to #{LONGEST_NAME} characters and without a link.") unless Names.clean(party, LONGEST_NAME)
      refuse("#{named}: the date must be before the books start, on #{start.to_s("%B %-d, %Y")}.") unless OLDEST <= issued < start
      refuse("#{named}: the due date is before its date.") if due_date < issued
      refuse("#{named}: the due date is too far away.") if due_date > @now.shift(years: 5)
      refuse("#{named}: what is still owed must be above zero.") unless due.in?(1..Money::MOST)
    end

    private def check_twice(what : String, documents : Array({String, String})) : Nil
      twice = documents.map { |party, number| {Names.plain(party).downcase, Names.plain(number).downcase} }.tally.find { |_, count| count > 1 }
      refuse("#{what} #{shown(twice[0][1])} is in the list twice.") if twice
    end

    private def shown(number : String) : String
      Names.plain(number)[0, LONGEST_TEXT]
    end

    # --- The entry

    private def lines(given : OpeningBalances) : Array(JournalLine)
      refuse("This is more than an account can hold.") unless given.bank.abs <= MOST_BALANCE && given.balances.all?(&.amount.abs.<= MOST_BALANCE)
      amounts = [
        {"1010", given.bank},
        {"1020", given.invoices.sum(0_i64, &.due)},
        {"2010", given.bills.sum(0_i64, &.due)},
      ]
      given.balances.each do |balance|
        account = Chart.find(balance.account)
        refuse("#{account.name} comes from the bank balance, the invoices or the bills.") if Chart.control?(account.code)
        refuse("#{account.name} is there twice.") if amounts.any? { |code, _| code == account.code }
        amounts << {account.code, balance.amount}
      end
      amounts.compact_map { |code, amount| line(code, amount) }
    end

    private def line(code : String, amount : Cents) : JournalLine?
      return if amount == 0
      on_debit = (Chart.find(code).normal_side == "debit") == (amount > 0)
      on_debit ? JournalLine.debit(code, amount.abs) : JournalLine.credit(code, amount.abs)
    end

    private def check_balance(lines : Array(JournalLine)) : Nil
      refuse("There is nothing to bring along yet.") if lines.empty?
      difference = lines.sum(&.debit) - lines.sum(&.credit)
      return if difference == 0
      more, less = difference > 0 ? {"debits", "credits"} : {"credits", "debits"}
      refuse("The #{more} are #{Money.format(difference.abs)} more than the #{less}. Put the rest into an account, such as Owner's Equity.", "unbalanced")
    end

    # The last number the old books used.
    private def before(next_invoice : Int32?) : Int32
      return 0 unless next_invoice
      refuse("The next invoice number must be between 1 and 99,999,999.") unless next_invoice.in?(1..99_999_999)
      last = @books.last_invoice_number || 0
      refuse("Invoice #{last} is in these books already, so the next one is above it.") if next_invoice <= last
      next_invoice - 1
    end

    # --- The documents

    private def add_invoices(invoices : Array(OpeningInvoice), entry : JournalEntry) : Nil
      known = @books.customers.to_h { |customer| {customer.name.downcase, customer.id} }
      invoices.each do |invoice|
        name = Names.plain(invoice.customer)
        customer_id = known[name.downcase] ||= add_customer(name, invoice.email)
        item = InvoiceItem.new(description: "Still owed on #{entry.posting_date.to_s("%B %-d, %Y")}", quantity: 1, unit_price: invoice.due)
        @books.add_invoice Invoice.new(
          id: "old-#{Random::Secure.hex(8)}", number: nil, reference: Names.plain(invoice.number), state: InvoiceState::ISSUED,
          customer_id: customer_id, issue_date: invoice.issue_date, due_date: invoice.due_date, items: [item], tax_bps: 0,
          prepared_by: @actor_id, note: nil, entry_id: entry.id, revision: 1,
        )
      end
    end

    private def add_customer(name : String, email : String?) : String
      customer = Customer.new(id: "c-#{Random::Secure.hex(8)}", name: name, terms_days: USUAL_TERMS, email: email.try(&.strip.downcase).presence)
      @books.add_customer(customer)
      customer.id
    end

    private def add_bills(bills : Array(OpeningBill), entry : JournalEntry) : Nil
      # As with bills that arrive later, or those would not find these.
      known = Names::Directory(String).new
      @books.vendors.each { |vendor| known.add(vendor.name, vendor.id) }
      bills.each do |bill|
        name = Names.plain(bill.vendor)
        vendor_id = known.find(name) || known.add(name, add_vendor(name))
        number = Names.plain(bill.number)
        refuse("Bill #{number} from #{name} is in these books already.") if @books.bill_numbered(vendor_id, number)
        @books.add_bill Bill.new(
          id: "old-#{Random::Secure.hex(8)}", vendor_id: vendor_id, number: number, bill_date: bill.bill_date, due_date: bill.due_date,
          amount: bill.due, paid: 0_i64, account: "2010", voided: false, entry_id: entry.id, proposal_id: nil, revision: 1, opening: true,
        )
      end
    end

    # As with any new vendor, the bank details on their first bill have to be confirmed.
    private def add_vendor(name : String) : String
      vendor = Vendor.new(id: "v-#{Random::Secure.hex(8)}", name: name, bank_last4: "")
      @books.add_vendor(vendor)
      vendor.id
    end

    private def refuse(message : String, code : String = "invalid_input") : NoReturn
      Northstar.refuse(code, message)
    end
  end
end
