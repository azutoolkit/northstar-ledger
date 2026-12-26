---
description: "Money a customer pays ahead: asking for it, keeping it, using it on an invoice, and paying it back."
---

# Deposits

A deposit is money a customer paid before there was an invoice for it. The company owes it until it is used or paid back,
so it is no revenue, and it is kept in 2300 Customer Deposits.

## Keeping a deposit

When a bank line is matched, what came in can be kept as a deposit for a customer: all of it, or the rest after the
invoices it pays. A person says so. No line becomes a deposit by itself.

## Asking for one

A customer's page has **Ask for a deposit**. A request has a number of its own, a date to pay by, a PDF and a private
page, and goes out by mail like an [invoice](invoices.md#sending). It changes nothing in the books until it is paid, by
bank transfer or [online](connections.md#being-paid-online). While it is unpaid it can be withdrawn, but not changed. Sending,
links and PDFs need the server.

## Using it

An open invoice offers **Use deposit** when its customer has one, for all of it or a part. A person decides, and can take
it back. The invoice then says how much of it was paid from a deposit.

## Paying it back

- When the money goes back from the bank, the outgoing line is matched to the deposit. Above the
  [limit](people-and-limits.md#above-the-limit-without-a-bill) only an owner may do that.
- A refund or a dispute at Square or PayPal lowers the deposit it was paid as. If too little of it is left, a use has to
  be taken back first.

## What has to be undone first

A deposit that was used or paid back in part cannot be unmatched at the bank before that is taken back. Unmatching the
deposit of a request opens that request again, so its page can be paid once more: withdraw it if nobody should. An invoice with a
deposit on it cannot be voided before that either.

## What is posted

| What happens | Debit | Credit |
|---|---|---|
| It arrives at the bank | 1010 Cash | 2300 Customer Deposits |
| It is paid online | 1030 AR Clearing | 2300 Customer Deposits |
| It is used on an invoice | 2300 Customer Deposits | 1020 Accounts Receivable |
| It is paid back from the bank | 2300 Customer Deposits | 1010 Cash |
| It is refunded at Square or PayPal | 2300 Customer Deposits | 1030 AR Clearing |

Sales tax is booked with the invoice and not with the deposit. Some states tax a deposit when it arrives: ask your
accountant.

Deposits from before these books cannot be brought along.

## See also

- [Invoices](invoices.md)
- [Bank](bank.md)
- [Vendors, customers and credits](vendors-and-credits.md)
