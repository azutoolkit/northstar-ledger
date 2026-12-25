require "./reader"

module Northstar
  # Turns the model's answer into payments that can be billed, or says why it cannot.
  class SalesDocuments::Answer
    KINDS        = %w[contract quote order invoice]
    MOST         =  60
    LONGEST_TEXT = 120
    LONGEST_NAME = 200
    ITEMS        = Invoices::Drafting::MAX_ITEMS
    # Percentages are read to four digits after the point.
    WHOLE   = 1_000_000_i64
    PERCENT = /\A([0-9]{1,3})(?:\.([0-9]{1,4}))?%?\z/
    COUNT   = /\A([0-9]{1,4})(?:\.0+)?\z/
    # A price of one may have parts of a cent, and a quantity may have parts.
    DECIMAL = /\A(-?)([0-9]{1,9})(?:\.([0-9]{1,8}))?\z/
    PARTS   = 100_000_000_i128

    @concerns = [] of String
    @terms_days : Int32?
    @base : Cents?
    # Whether payments of before are left out.
    @partly = false

    def initialize(@said : SalesDocuments::Reader::Reading, @today : Day)
      @terms_days = @said.days_to_pay.strip.to_i?.try { |days| days if 0 <= days <= 365 }
      # What percentages are of.
      @base = (subtotal || total.try { |all| all - (tax || 0_i64) }).try { |price| price if price > 0 }
    end

    def facts : SalesFacts
      check_kind
      once, again = once(), again()
      payments = once + again
      unusable("There is nothing to bill in this file.") if payments.empty?
      if payments.size > MOST
        @concerns << "The file has #{payments.size} payments. Only the first #{MOST} are listed."
        payments = payments.first(MOST)
      else
        check_sums(again.size)
      end
      check_dates(payments)
      SalesFacts.new(
        kind: @said.kind, number: clean(@said.number).presence, seller: clean(@said.seller)[0, LONGEST_NAME], buyer: buyer,
        summary: clean(@said.summary), price: @base, taxed: taxed?, tax_bps: tax_bps, tax: tax, payments: payments, concerns: @concerns.uniq,
      )
    end

    # Whether the company was sent this, instead of having sent it.
    def self.for_buyer?(facts : SalesFacts, company : String) : Bool
      ours = Names::Company.of(company).base
      Names::Company.of(facts.buyer.name).base == ours && Names::Company.of(facts.seller).base != ours
    end

    private def check_kind : Nil
      unusable("This does not look like a contract, a quote, an order or an invoice.") unless @said.kind.in?(KINDS)
      currency = clean(@said.currency)[0, 10]
      unusable("This file does not say its currency. Only US dollars can be billed.") if currency.empty?
      unusable("This file is in #{currency}. Only US dollars can be billed.") unless currency.upcase == "USD"
    end

    private def buyer : SalesBuyer
      email = clean(@said.buyer_email).downcase
      address = Names.lines(@said.buyer_address, *Contact::ADDRESS)
      SalesBuyer.new(name: clean(@said.buyer)[0, LONGEST_NAME], email: Contact.email?(email) ? email : nil, address: address.presence)
    end

    # The payments the file lists.
    private def once : Array(SalesPayment)
      amounts = amounts()
      @said.payments.each_with_index.compact_map do |payment, index|
        label = short(payment.label).presence || "Payment #{index + 1}"
        issue_date, due_date = days(day(payment.invoice_date), day(payment.due_date))
        items, note = items(payment, label, amounts[index])
        @concerns << "The file does not say what “#{label}” comes to, so it is not listed." if items.empty? && amounts[index].nil?
        SalesPayment.new(label: label, issue_date: issue_date, due_date: due_date, items: items, note: note) unless items.empty?
      end.to_a
    end

    # What each payment comes to.
    private def amounts : Array(Cents?)
      amounts = @said.payments.map { |payment| cents(payment.amount) || share(payment) }
      if amounts.size == 1 && @said.recurring.every == "none" && @said.payments.first.items.empty?
        amounts[0] ||= @base
      end
      give_rest(amounts)
    end

    # Shares become cents, and the last one takes what rounding left over. Three times 33.3% is meant to be everything.
    # Three times 20% is not.
    private def give_rest(amounts : Array(Cents?)) : Array(Cents?)
      last, base = @said.payments.last?, @base
      return amounts if last.nil? || base.nil? || last.percent.blank? || !last.amount.blank?
      rest = base - amounts[...-1].sum(0_i64) { |amount| amount || 0_i64 }
      left_over = (rest - (amounts.last || 0_i64)).abs
      return amounts unless rest > 0 && left_over <= {base // 100, amounts.size.to_i64}.max
      # 33.3% three times is a way of writing a third. 40%, 30% and 29% may be a mistake.
      @concerns << "The shares in the file do not quite come to everything. The last payment takes the rest." if left_over > {base // 500, amounts.size.to_i64}.max
      amounts[-1] = rest
      amounts
    end

    private def share(payment : SalesDocuments::Reader::Payment) : Cents?
      return if payment.percent.blank?
      base = @base || unusable("The file gives shares of a price, and the price could not be read.")
      Money.share(base, percent(payment.percent) || unreadable, WHOLE)
    end

    # What goes on the invoice, and what it cannot say. An invoice has whole quantities and nothing below zero.
    private def items(payment : SalesDocuments::Reader::Payment, label : String, amount : Cents?) : {Array(InvoiceItem), String?}
      items, discount = printed_items(payment, label, amount)
      sum = items.sum(0_i64, &.total)
      return single_amount(payment, label, amount, discount) if sum == 0
      @concerns << "The items of “#{label}” come to #{Money.format(sum - discount)}, and the file says #{Money.format(amount)}." if amount && sum - discount != amount
      notes = [] of String
      if items.size > ITEMS
        notes << "The file has #{items.size} items, and an invoice takes #{ITEMS}, so they are one here."
        items = [single(label, sum)]
      end
      notes << "The file takes off #{Money.format(discount)}, and these items do not. Lower a price to give the discount." if discount > 0
      {items, notes.join(' ').presence}
    end

    # The items worth something, and all that is taken off them.
    private def printed_items(payment : SalesDocuments::Reader::Payment, label : String, amount : Cents?) : {Array(InvoiceItem), Cents}
      discount = (cents(payment.discount) || 0_i64).abs
      items = [] of InvoiceItem
      payment.items.each do |said|
        value = worth(said)
        # What the payment comes to is enough where an item does not say what it comes to.
        return {[] of InvoiceItem, discount} if value.nil? && amount
        value || unreadable
        value < 0 ? (discount -= value) : (items << item(said, value, label) if value > 0)
      end
      {items, discount}
    end

    # A stated amount is what is left after the discount. The whole price, or a share of it, may not be.
    private def single_amount(payment : SalesDocuments::Reader::Payment, label : String, amount : Cents?, discount : Cents) : {Array(InvoiceItem), String?}
      return {[] of InvoiceItem, nil} unless amount && amount > 0
      note = "The file takes off #{Money.format(discount)}. Check whether this amount is what is left." if discount > 0 && payment.amount.blank?
      {[single(label, amount)], note}
    end

    # Nil when the file does not say.
    private def worth(said : SalesDocuments::Reader::Item) : Cents?
      if amount = cents(said.amount)
        return amount
      end
      price = decimal(said.unit_price) || return
      count = said.quantity.blank? ? PARTS : decimal(said.quantity) || return
      # Half a cent goes up, away from zero.
      worth = ((price * count).abs * 200 + PARTS * PARTS) // (PARTS * PARTS * 2)
      unreadable if worth > Money::MOST
      price * count < 0 ? -worth.to_i64 : worth.to_i64
    end

    private def item(said : SalesDocuments::Reader::Item, amount : Cents, label : String) : InvoiceItem
      description = short(said.description).presence || label
      quantity, price = COUNT.match(said.quantity.strip).try(&.[1].to_i), whole_cents(said.unit_price)
      if quantity && price && quantity > 0 && price > 0 && price * quantity == amount && price <= Invoices::Drafting::MAX_PRICE
        return InvoiceItem.new(description: description, quantity: quantity, unit_price: price)
      end
      single(quantity == 1 || said.quantity.blank? ? description : with_quantity(description, said.quantity), amount)
    end

    # "Consulting (1.5)", because the quantity itself has to be one.
    private def with_quantity(description : String, quantity : String) : String
      count = " (#{clean(quantity)[0, 12]})"
      description[0, LONGEST_TEXT - count.size] + count
    end

    private def single(description : String, amount : Cents) : InvoiceItem
      unreadable if amount > Money::MOST
      InvoiceItem.new(description: description, quantity: 1, unit_price: amount)
    end

    # What repeats, one by one. Without an end it is this period and the ones that follow.
    private def again : Array(SalesPayment)
      fee = @said.recurring
      return [] of SalesPayment if fee.every == "none"
      label = short(fee.label).presence || "Fee"
      amount = cents(fee.amount)
      @concerns << "The file does not say what “#{label}” comes to, so it is not listed." unless amount
      return [] of SalesPayment unless amount && amount > 0
      @concerns << "The file does not say when “#{label}” begins, so it is listed from today." unless day(fee.start)
      first, last = day(fee.start) || @today, day(fee.end)
      days, @partly = SalesDocuments::FeeDays.of(fee.every, first, last, @today, MOST)
      check_span(label, fee.every, first, last)
      days.map do |day|
        issue_date, due_date = days(day, nil)
        SalesPayment.new(label: label, issue_date: issue_date, due_date: due_date, items: [single(from(label, day), amount)], note: nil)
      end
    end

    # What is not among the payments of a fee, and a person may expect there.
    private def check_span(label : String, every : String, first : Day, last : Day?) : Nil
      @concerns << "“#{label}” began earlier. Only this period and the ones after it are listed." if @partly
      if last.nil?
        @concerns << "“#{label}” has no end in the file. #{SalesDocuments::FeeDays::AHEAD} payments are listed, and later ones need an invoice of their own."
      elsif last < first
        @concerns << "The file has “#{label}” end before it begins. Only its first payment is listed."
      elsif SalesDocuments::FeeDays.begins?(every, first, last)
        @concerns << "“#{label}” ends on #{written(last)}, the day another period would begin. That one is not listed."
      end
    end

    # "Coffee service, from January 15, 2027": which of many it is, on the invoice itself.
    private def from(label : String, day : Day) : String
      period = ", from #{written(day)}"
      label[0, LONGEST_TEXT - period.size] + period
    end

    private def written(day : Day) : String
      day.to_s("%B %-d, %Y")
    end

    # The day of the invoice and the last day to pay. If the file only says when to pay, the invoice goes out as many days
    # before as it gives the buyer.
    private def days(issue : Day?, due : Day?) : {Day?, Day?}
      issue ||= due.try { |last| last - (@terms_days || 0).days }
      due ||= @terms_days.try { |terms| issue.try(&.+(terms.days)) }
      due = nil if issue && due && due < issue
      {issue, due}
    end

    private def check_sums(repeats : Int32) : Nil
      check_total
      # Without an end there is no whole price to compare with.
      return if @partly || (repeats > 0 && @said.recurring.end.blank?)
      return unless base = @base
      # A discount is not taken off the items, so it is what was read that is compared.
      asked = amounts.each_with_index.sum(0_i64) { |amount, index| amount || printed(@said.payments[index]) }
      asked += (cents(@said.recurring.amount) || 0_i64) * repeats
      @concerns << "The payments come to #{Money.format(asked)}, and the file says #{Money.format(base)} before tax." if asked != base
    end

    private def check_total : Nil
      before, all, on_top = subtotal, total, tax || 0_i64
      return if before.nil? || all.nil? || before + on_top == all
      @concerns << "The file's own total does not add up: #{Money.format(before)} and #{Money.format(on_top)} of tax are not #{Money.format(all)}."
    end

    private def printed(payment : SalesDocuments::Reader::Payment) : Cents
      payment.items.sum(0_i64) { |item| worth(item) || 0_i64 } - (cents(payment.discount) || 0_i64).abs
    end

    private def check_dates(payments : Array(SalesPayment)) : Nil
      missing = payments.count(&.issue_date.nil?)
      return if missing == 0
      @concerns << (missing == 1 && payments.size == 1 ? "The file has no date. The draft gets today's." : "#{missing} of #{payments.size} payments have no date. Their drafts get today's.")
    end

    private def subtotal : Cents?
      positive(@said.subtotal)
    end

    private def total : Cents?
      positive(@said.total)
    end

    private def tax : Cents?
      positive(@said.tax)
    end

    private def positive(text : String) : Cents?
      cents(text).try { |amount| amount if amount > 0 }
    end

    private def tax_bps : Int32?
      percent(@said.tax_rate).try { |rate| (rate // 100).to_i }.try { |bps| bps if bps > 0 }
    end

    private def taxed? : Bool
      !(tax || tax_bps).nil?
    end

    # In millionths, so 33.3 is 333,000.
    private def percent(text : String) : Int64?
      return unless match = PERCENT.match(text.strip)
      parts = match[1].to_i64 * 10_000 + (match[2]? || "").ljust(4, '0').to_i64
      parts if parts <= WHOLE
    end

    private def cents(text : String) : Cents?
      return if text.blank?
      amount = Documents::BillAnswer.cents(text) || unreadable
      unreadable if amount.abs > Money::MOST
      amount
    end

    # In hundred-millionths, so 0.045 is 4,500,000.
    private def decimal(text : String) : Int128?
      return unless match = DECIMAL.match(text.strip)
      parts = match[2].to_i128 * PARTS + (match[3]? || "").ljust(8, '0').to_i128
      match[1].empty? ? parts : -parts
    end

    # A price an invoice can have: "0.045" is none.
    private def whole_cents(text : String) : Cents?
      cents, rest = ((decimal(text) || return) * 100).divmod(PARTS)
      cents.to_i64 if rest == 0 && cents.abs <= Money::MOST
    end

    private def day(text : String) : Day?
      day = Dates::WIRE.parse(text.strip)
      day if day.year.in?(2000..2100)
    rescue Time::Format::Error | ArgumentError
      nil
    end

    private def clean(text : String) : String
      Documents::BillAnswer.clean(text)
    end

    private def short(text : String) : String
      clean(text)[0, LONGEST_TEXT].rstrip
    end

    private def unreadable : NoReturn
      unusable("An amount in this file could not be read.")
    end

    private def unusable(reason : String) : NoReturn
      raise Documents::BillReader::Unusable.new(reason)
    end
  end
end
