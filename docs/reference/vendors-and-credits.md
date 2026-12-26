---
description: "The page of a vendor or customer, who gets a 1099, and what to do with a credit from a vendor."
---

# Vendors, customers and credits

**Vendors** and **Customers** are the people behind the bills and invoices, with everything there ever was between
them and the company.

## Vendors and customers

**Customers** and **Vendors** list what is open with each, and how much of it is late. A customer's page has their
address, email and days to pay, which count for new invoices, and all their invoices, [repeating
invoices](repeating-invoices.md), [deposits](deposits.md) and requests for one. A vendor's page has their contact
and bank details, their 1099, and all their bills and credits. A vendor's name never changes, because bills are
recognized by it.

The first bill of a vendor adds them. **Add a vendor** does so before that. The list shows what each was paid this year.

## 1099

A vendor's page says which form they get for a year: **None**, **Services** (1099-NEC) or **Rent** (1099-MISC).
**Undecided** is not the same as none: the [1099 report](reports.md#1099) asks about them when they were paid for what
forms are often for.

- With a form go the legal name and the tax number, both from the vendor's W-9. The address is the vendor's own.
- A tax number is stored encrypted, and only its last four digits are shown again. It needs the server.
- Choosing **None** or **Undecided** deletes the tax number. Its last four digits stay in the record of what was done, which is never changed.

## Credits from vendors

A credit from a vendor is uploaded like a bill and waits in the queue, or is typed in under **Bills**. It is never
posted automatically. Northstar suggests where to use it, and a person decides: on bills of the same vendor, whole or
in part. If the vendor sends the money instead, the bank line is matched to the credit. Using it can be taken back.

## Statements for customers

**Statement**, on a customer's page, shows their account for any days, a year at most: what they owed before, each
invoice, payment and credit, and what they owe after, with how late that is. What they owe after is always what
[aging](reports.md#aging) says for that day.

- Something taken back within the same days is left out, together with what took it back.
- Deposits not used yet are shown below it, and are not taken off what is owed.
- It can be printed or downloaded as CSV. With the server it is also a PDF, and **Send** mails it with a message of your
  own. No statement goes out by itself, and there is no link to one.

## See also

- [Bills](bills.md)
- [Invoices](invoices.md)
- [Overview, reports and aging](reports.md)
