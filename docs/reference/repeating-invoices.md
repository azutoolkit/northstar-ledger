---
description: "Invoices that come back every week, month, quarter or year, as drafts or sent by themselves."
---

# Repeating invoices

An invoice that comes back is set up once, on the customer's page or under **Invoices**, **Repeating**. Northstar then
writes one for each of its days. This needs the server and its worker.

## The days

- It comes back every week, month, quarter or year from a first day on, and may have a last day. The first day cannot
  have passed.
- The 31st is the last day of a shorter month, and the 31st again after it.
- No day is billed twice. Days missed while the server was down are made up. If the month is locked by then, the invoice
  gets today's date. The days to pay count from the day it is written.

## As a draft, or sent by itself

Each one is set to write **drafts** for a person to finalize, which is what it starts with, or to finalize and mail the
invoice without asking. Whoever switches that on allows it. Above the
[limit](people-and-limits.md#above-the-limit-without-a-bill) only an owner may, and changing one counts as allowing it
again.

It stays a draft after all, posts nothing and says why on the overview and on the draft, if

- the customer has no email address, or another one than when sending was allowed,
- the sales tax rate changed, or an account on it was retired,
- the limit was lowered below its amount, or
- whoever allowed it may no longer do so.

## Pausing and stopping

Days that pass while it is paused are not billed later. Stopping it is for good. The invoices it wrote stay.

## See also

- [Invoices](invoices.md)
- [People and limits](people-and-limits.md)
