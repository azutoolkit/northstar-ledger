require "./changing"

module Northstar
  # Lets a deposit pay part of an invoice of the same customer. A person decides it.
  class Deposits::UseService
    include CommandService
    include Deposits::Changing

    def call(id : String, revision : Int32, invoice_id : String, amount : Cents) : Deposits::ChangeResponse
      deposit = deposit(id, revision)
      invoice = invoice_for(deposit, invoice_id)
      Northstar.refuse("invalid_input", "The amount must be above zero.") if amount <= 0
      Northstar.refuse("overpaid", "Only #{Money.format(deposit.left)} is left of this deposit.") if amount > deposit.left
      Northstar.refuse("overpaid", "Only #{Money.format(invoice.due)} is still owed.") if amount > invoice.due
      use_id = "use-#{deposit.id}-#{deposit.revision}"
      # It is the invoice's, because that is what its customer owes less of.
      entry = post(invoice, SourceType::DEPOSIT, today, "Deposit used on #{label(invoice)}", use_id, [JournalLine.debit("2300", amount), JournalLine.credit("1020", amount)])
      use = DepositUse.new(id: use_id, on: today, invoice_id: invoice.id, amount: amount, entry_id: entry.id)
      @books.add_deposit_use(deposit.id, use)
      account = InvoiceAccount.new(invoice)
      account.cover(amount)
      finish("use_deposit", deposit.copy_with(uses: deposit.uses + [use]), account, entry)
    end

    private def invoice_for(deposit : Deposit, id : String) : Invoice
      invoice = @books.invoice(id) || Northstar.refuse("not_found", "This invoice does not exist.")
      Northstar.refuse("wrong_state", "This invoice is not open.") unless invoice.state.issued?
      Northstar.refuse("invalid_input", "This deposit is from another customer.") if invoice.customer_id != deposit.customer_id
      invoice
    end
  end
end
