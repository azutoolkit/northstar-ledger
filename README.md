# Northstar Ledger

Agents prepare the entries, a person decides, and only balanced entries are posted. The interface is here, and
[`server/`](server/README.md) keeps the books in PostgreSQL. Both run on sample books for a made-up coffee company.

```bash
npm install
npm run dev     # http://localhost:3000
```

This needs no server: the browser keeps the books. To keep them on the server, start it as its README says, then:

```bash
NORTHSTAR_API_URL=http://127.0.0.1:4000 npm run dev
```

Only then can bills be added as files. To run it for real, build it with `NEXT_PUBLIC_BOOKS=server npm run build` and put
`deploy/Caddyfile` in front, as [the server's README](server/README.md#in-production) says.

The name at the bottom left opens the sample settings: act as another person (large bills need two), change the theme,
simulate an outage, or start over. The clock is fixed at December 24, 2026, so the sample always reads the same.

## Rules

- Money is whole cents. An entry needs equal debits and credits and an open period.
- A posted entry never changes. Undoing an approval posts a reversing entry.
- A duplicate can only be rejected. A closed period needs another posting date, and no bill is posted ahead of time.
- A bill can be split over up to 20 accounts, and the parts have to come to its total. It is never posted automatically, and
  changing the parts takes back earlier approvals.
- **Accounts** is the company's own list. An owner adds accounts, renames any and retires those not in use. The
  first digit of the number says what an account is: 1 asset, 2 liability, 3 equity, 4 revenue, 5 to 9 expense. Number and kind never
  change, because statements of closed months would change with them. A retired account keeps its past and cannot be chosen, and
  one that nothing names can be removed. The accounts Northstar posts to by itself can only be renamed.
- An item on an invoice can go to a revenue account of the company's own. Otherwise it goes to Sales Revenue.
- A credit from a vendor is uploaded like a bill and waits in the queue, or is typed in under **Bills**. It is never posted
  automatically. Northstar suggests where to use it, and a person decides: on bills of the same vendor, whole or in part. If the
  vendor sends the money instead, the bank line is matched to the credit. Using it can be taken back.
- A changed bank account needs a call to the vendor and two people, at any amount, also when
  the known one was taken back. Undoing the bill brings the old account back. The first account of a new vendor needs the
  call and one person.
- A bill that names no bank account, that looks like one already recorded, waiting or rejected, or whose vendor differs from
  a known one only in being an LLC or an Inc. never posts by itself. Neither does one whose usual account was retired. The screen says why.
- In the sample, up to 1,000.00 with a score of 90 or more is posted automatically, and above 10,000.00 two people must
  approve. **Settings** changes both.
- **Customers** and **Vendors** list what is open with each, and how much of it is late. A customer's page has their address, email
  and days to pay, which count for new invoices, and all their invoices. A vendor's page has their bank details, and all their
  bills and credits. A vendor's name never changes, because bills are recognized by it.
- **Overview** shows where the company stands: cash, what is owed, what needs attention, the next 30 days, the last months, and
  the switches for what happens without a person. The cash ahead assumes that everybody pays on the day it is due, and leaves
  out late invoices and undecided bills. What is left over in a month is no profit: stock is an asset here, and using it is
  never posted.
- **Reports** has the income statement, balance sheet and cash flow for a month, a quarter, a year or days of your own, to
  print or as CSV. It says itself what is missing from them: stock used and wear are never posted here, so profit is too
  high for a company that sells stock.
- **Aging**, also under **Reports**, shows who owes the company and whom it owes, by how many days late: 1–30, 31–60, 61–90 and over
  90. A customer or vendor opens to its invoices or bills. It can be read as of any earlier day, and its total is always what
  Accounts Receivable or Accounts Payable held on that day. Credits not used yet have a column of their own.
- A finalized invoice can be sent: by mail with a PDF, or as a private link that opens without an account and can be
  replaced. **Settings** has the logo, address, color and payment instructions on it, for owners only, because they say
  where money goes. Sending, links and PDFs need the server.
- Under **Settings**, an owner connects the company's own Square or PayPal account. The page of an invoice then has a button to
  pay what is due at that service, and the payment comes into the books by itself. Its fee and the payout to the bank follow.
  Nothing is given back from here: a refund is made at the service, and appears here. This needs the server.
- Also under **Settings**, an owner connects one bank account: at most banks in the United States by signing in there, or at
  Mercury with a token that can only read. Its lines then come in by themselves, and those the books already have are
  recognized. If the bank takes a line back, an opposite one comes in, and nothing is ever removed. **Bank** shows what the bank says
  it holds beside its lines here. Statements cannot be imported meanwhile. This needs the server.
- **Accounting export** (from **Reports** or **Settings**) sends every posted entry to QuickBooks Online, Xero or NetSuite within
  minutes, once, unchanged and with its own date. An owner chooses the first month and which account belongs to which. What the
  other side refuses, such as an entry in a month closed there, waits with its reason until somebody tries again. Nothing comes
  back from there. This needs the server. The journal can always be downloaded as CSV.
- A payout is matched to one bank line with everything in it: payments, refunds and fees. Refunds, disputes, payments no invoice
  was waiting for and sales from the company's own shop are in no account until a person says what they were. The overview,
  **Close** and **Bank** list them.
- After signing in, owners start on the overview and everybody else on the queue, unless a link led somewhere.
- Whoever adds bills of one vendor cannot approve them alone once they pass that limit together within 30 days.
- Without a bill behind it, only an owner may go above the limit: a credit note, a write-off, a credit from a vendor that was typed in, voiding an invoice, a bank fee
  or a bank line put straight on an account. A write-off counts what was credited before.
- Where only one person may approve, that person is enough, except above the limit.
- A contract, a quote, an order or an invoice from another tool can be uploaded under **Invoices**, as a PDF or a picture. It lists
  the payments it asks for, and a person chooses which become drafts now. The rest stay listed. Nothing is numbered, posted or
  sent by itself, and a new customer is added only when somebody says so. A payment is on one invoice at a time. This needs the server.
- A draft may have a date still to come, and is finalized from that day on.
- An invoice is a draft until it is finalized: then it gets the next number, posts to receivables and cannot be edited.
  Corrections are credit notes, a reversed payment or, while nothing is paid, voiding it.
- A payment waits in AR Clearing, or AP Clearing for bills, until a bank line is matched to it. Nobody can pay or credit more than is owed.
- A payment to a vendor that was made elsewhere is written down on the bill, whole or in part. It can be taken back until it is
  matched to the bank.
- **Pay bills** pays up to 100 bills together, with a file for the company's own bank (NACHA) or through Plaid. Nothing leaves
  before somebody releases it, with a code if they use an authenticator app. Above the limit for bills it takes a second person,
  and what one person released alone within a day counts together. **Payments** lists what became of each.
- A vendor is paid only on bank details that somebody else confirmed, by calling the vendor and typing both numbers again. They have
  to end like the account on the vendor's approved bills. If they change, payments that wait stop.
- A bill in a payment that waits cannot be paid in any other way. One that comes back is owed again, and the owners get a mail.
- A bank file always holds the same, however often it is downloaded. Its bills count as paid once somebody says that it was
  uploaded. This also works in the browser alone, with made-up numbers.
- Plaid pays from money that lies there, account 1015. What is missing moves from the bank first, which takes about four business
  days. This needs the server, and works for one company only: the one of whoever runs it. What lay there before, Plaid's fees and
  payments made in its dashboard show as a difference, until an owner says what they were.
- Open invoices always add up to Accounts Receivable, and open bills less unused credits to Accounts Payable.
- A bank line is matched to payments on their way, to open invoices or bills (one line can pay several, and may leave the last
  one partly paid) or to an account such as bank fees. It settles by itself only when one payment has that exact amount.
- A deposit that falls short is a fee only when a person accepts it, and never above 10%.
- What separates the bank balance from Cash is always exactly the lines not matched yet. Undoing a match posts the
  opposite entries. A line from a locked month is explained with today's date.
- Two lines of opposite amounts can cancel each other out, although the bank does not say that they belong together. Above the limit
  for bills only an owner may say so. When a whole bank file comes back in one line, undo the match of the file, take back its
  payments, and let the two lines cancel each other out.
- Months are locked for good, in order, by an owner, once they are over and while the ledger agrees with its documents.
- Books may begin with what the company had and owed before: an owner brings it along under **Settings**, on the server only.
  Money that was on its way then stays an open invoice or an unpaid bill until it reaches the bank.
- Owners decide who is in the company, its limits, and what may happen without a person. Bookkeepers do the daily work.
  Viewers only look.
- The score comes from the evidence in the books, never from the agent's own claim.

## Keys

`J` `K` move, `Enter` opens, `A` approves, `E` edits, `R` rejects, `Z` undoes. On an invoice, `P` records a payment, `C`
credits it and `S` sends it; `N` starts a new one. `M` matches a bank line. `0` to `9`, `V` (vendors) and `U` (customers)
change screen, `Cmd` or `Ctrl` + `K` searches, `?` lists them all.

## Structure

| Folder | What it holds | May import |
|---|---|---|
| `src/ledger` | The rules, as pure functions | nothing |
| `src/ui` | Buttons, sheets, toasts and theme | nothing |
| `src/data` | The client, sample books and hooks | `ledger` |
| `src/features` | Queue, ledger, accounts, bills, vendors, invoices, customers, bank, close, settings, signing in, command palette, shell | all of the above |
| `src/app` | Routes | features |

ESLint enforces the table and refuses `any`.

A decision shows at once: the screen is the confirmed books with every unconfirmed command applied on top. When one
fails it leaves the pile, so there is nothing to roll back, and trying again reuses the same key and cannot post twice.

## The two clients

`src/data/client.ts` is all the interface asks of whoever keeps the books. `mock-client.ts` answers from the browser,
`http-client.ts` from the server. The rules in `src/ledger` make an answer instant; the server applies its own copy and
decides. `src/data/server-fixtures.test.ts` writes 1,080 commands with the answers this side gives, and the server's specs
fail unless it gives the same ones. After changing a rule, run `npx vitest run -u` and then change the server.

`src/proxy.ts` gives every page a policy that lets only its own scripts run and lets no other site show it.

With the server, `src/app/(auth)` holds the screens for signing in, and `src/data/session.tsx` who is signed in.

`load` answers with the working set (`src/ledger/working-set.ts`): the work that is open and whatever the rules need to
judge it, with every account's balance. It grows with open work and not with the years. Lists that go back further come
50 rows at a time (`src/ledger/history.ts`), a drawer asks for its own document, and the palette searches everything.
`use-ledger.tsx` lays these parts over each other, so commands and Undo work on all of them alike.

## Checks

```bash
npm run typecheck
npm run lint
npm test          # rules, including random sequences of decisions and invoice and bank commands
npm run build && npm run e2e
```

The browser tests run against whichever client was built. For the server, build with
`NEXT_PUBLIC_BOOKS=server`, set `NORTHSTAR_API_URL` for the tests, where `tests/front-door.mjs` stands in for Caddy, and leave the server and its worker running with `TRIES_PER_ADDRESS=2000`, `MAIL_FROM=books@northstar.example`, `ANTHROPIC_API_KEY=any` and
`ANTHROPIC_BASE_URL=http://127.0.0.1:4180`, where `node tests/stand-in-reader.mjs` answers instead of Claude. `node tests/stand-in-payments.mjs` stands in for Square,
PayPal, Plaid and Mercury, `node tests/stand-in-ledgers.mjs` for QuickBooks, Xero and NetSuite, and each says at its top which variables it needs. Give the server and the worker the same `NORTHSTAR_SECRET`. The server's
own checks are in its README.
