---
description: "Matching what the bank says with what the books say."
---

# Bank

Every line of the bank statement is explained by something in the books: a payment, an invoice, a bill, a credit or an
account.

## On the way to the bank

A payment waits in AR Clearing, or AP Clearing for bills, until a bank line is matched to it. Nobody can pay or credit
more than is owed.

## Matching

- A bank line is matched to payments on their way, to open invoices or bills (one line can pay several, and may leave
  the last one partly paid) or to an account such as bank fees. It settles by itself only when one payment has that
  exact amount.
- What is for no invoice can be kept as a [deposit](deposits.md) of a customer, and money that goes back is matched to it.
- A payment that falls short is a fee only when a person accepts it, and never above 10%.
- What separates the bank balance from Cash is always exactly the lines not matched yet. Undoing a match posts the
  opposite entries. A line from a locked month is explained with today's date.

## Lines that cancel each other out

Two lines of opposite amounts can cancel each other out, although the bank does not say that they belong together.
Above the limit for bills only an owner may say so. When a whole bank file comes back in one line, undo the match of
the file, take back its payments, and let the two lines cancel each other out.

## See also

- [Connections](connections.md)
- [Paying bills](paying-bills.md)
- [Months and opening balances](months.md)
