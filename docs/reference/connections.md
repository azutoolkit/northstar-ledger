---
description: "Square, PayPal, your bank, QuickBooks Online, Xero and NetSuite."
---

# Connections

An owner connects the company's own accounts, by signing in at the service or with a key made there. All of this needs
the server.

## Being paid online

- Under **Settings**, **Connections**, an owner connects the company's own Square or PayPal account. The page of an
  invoice or a deposit request then has a button to pay what is due at that service, and the payment comes into the books by itself. Its
  fee and the payout to the bank follow. Nothing is given back from here: a refund is made at the service, and appears
  here. This needs the server.
- A payout is matched to one bank line with everything in it: payments, refunds and fees. Refunds, disputes, payments
  no invoice was waiting for and sales from the company's own shop are in no account until a person says what they
  were. Accounting software needs a counterpart for 2300 Customer Deposits before the first entry with it can go there. The overview, **Close** and **Bank** list them.

## The bank

Under **Settings**, **Connections**, an owner connects one bank account: at most banks in the United States by signing
in there, or at Mercury with a token that can only read. Its lines then come in by themselves, and those the books
already have are recognized. If the bank takes a line back, an opposite one comes in, and nothing is ever removed.
**Bank** shows what the bank says it holds beside its lines here. Statements cannot be imported meanwhile. This needs
the server.

## Accounting software

**Accounting export** (from **Reports**, or from **Settings**, **Connections**) sends every posted entry to QuickBooks
Online, Xero or NetSuite within minutes, once, unchanged and with its own date. An owner chooses the first month and
which account belongs to which. What the other side refuses, such as an entry in a month closed there, waits with its
reason until somebody tries again. Nothing comes back from there. This needs the server. The journal can always be
downloaded as CSV.

## See also

- [Invoices](invoices.md)
- [Bank](bank.md)
- [How the server does it](https://github.com/azutoolkit/northstar-ledger/blob/main/server/README.md#work)
