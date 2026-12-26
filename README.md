<div align="center">

<img alt="Northstar Ledger. Agents prepare the entries. A person decides. Only balanced entries are posted." src="docs/images/cover.webp" />

**Bookkeeping for small companies, where every figure can say why it is there**<br>
Bills · Invoices · Bank · Ledger · Close · Reports

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Crystal 1.22.1 or newer](https://img.shields.io/badge/crystal-%E2%89%A5%201.22.1-000000?logo=crystal)](https://crystal-lang.org/install/)
[![Next.js 16](https://img.shields.io/badge/next.js-16-000000?logo=nextdotjs)](https://nextjs.org/)
[![Built with Azu](https://img.shields.io/badge/built%20with-Azu-3dd2cc)](https://github.com/azutoolkit/azu)

[Try it](#try-it-in-a-minute) ·
[A tour](#a-tour) ·
[Documentation](docs/README.md) ·
[Run it for real](#run-it-for-real) ·
[Status](#status)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/overview-dark.webp">
  <img alt="The overview: cash, what customers owe, what the company owes, and what needs attention" src="docs/images/overview-light.webp">
</picture>

## Why Northstar Ledger

- **The evidence decides, not the agent.** Claude reads a bill. Whether it may post is worked out from the books: is the vendor known,
  is the amount usual, do the lines add up, is it here already. What the agent thinks of its own certainty is not asked.
- **A person has the last word.** What is unusual stops and says why. Large amounts take two people, and a changed bank account
  takes a call to the vendor.
- **History stays.** Debits equal credits, a posted entry never changes, and a locked month never opens again. PostgreSQL
  enforces all three, so a mistake in the code cannot get around them.

## Try it in a minute

You need Node.js 22 or newer. There is no server to start and no account to make: the browser keeps the books of a made-up
coffee company.

```bash
git clone https://github.com/azutoolkit/northstar-ledger
cd northstar-ledger
npm install
npm run dev     # http://localhost:3000
```

Open a stopped bill in the **Queue**, approve another one with `A`, and look at what it posted in the **Ledger**. `?` lists the keys.
[Getting started](docs/tutorials/getting-started.md) goes on from there, also with the server.

## A tour

**A bill becomes an entry.** Drop in a PDF or a picture. The queue shows what it will post, what was checked, and what is
missing. A regular bill below your limit can post by itself, if you allow it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/queue-dark.webp">
  <img alt="A bill in the queue, with the entry it will post, five checks, and a button to give the first of two approvals" src="docs/images/queue-light.webp">
</picture>

**An invoice gets paid.** Type it in or take it from a contract. Send it by mail with a PDF, or as a private link with a button to pay
with Square or PayPal. The payment and its fee come into the books by themselves.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/invoice-dark.webp">
  <img alt="A late invoice with its items, sales tax and history, and buttons to record a payment, send or credit it" src="docs/images/invoice-light.webp">
</picture>

**The bank agrees.** Connect a bank or import a statement. A line that exactly one payment explains can settle by itself. One line can also pay
several invoices, and what separates the bank from the books is always listed.

**The month closes.** An owner locks it once it is over and the ledger agrees with its documents. The statements compare it with the month
before, and say what they leave out.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/reports-dark.webp">
  <img alt="The income statement for December beside November" src="docs/images/reports-light.webp">
</picture>

## Everything in the box

Features marked *server* need the server. The rest also works in the browser alone.

| Area | What you get | Learn more |
|---|---|---|
| Bills | A queue with the reasons, two-person approval, split bills, duplicate and bank account checks. Reading files (*server*) | [Bills](docs/reference/bills.md) |
| Paying | Up to 100 bills at once with a bank file (NACHA), or through Plaid (*server*) | [Paying bills](docs/reference/paying-bills.md) |
| Vendors and customers | What is open and late with each, all their documents, credits from vendors, statements for customers | [Vendors, customers and credits](docs/reference/vendors-and-credits.md) |
| Invoices | Drafts, numbers, sales tax, credit notes, write-offs. Mail, PDF, private links and contracts (*server*) | [Invoices](docs/reference/invoices.md) |
| Repeating invoices | Every week, month, quarter or year, as a draft or sent by itself (*server*) | [Repeating invoices](docs/reference/repeating-invoices.md) |
| Deposits | Money paid ahead, kept until it is used or paid back. Requests by mail and online payment (*server*) | [Deposits](docs/reference/deposits.md) |
| Bank | Matching, fees, lines that cancel each other out. Statement import, or live lines from Plaid or Mercury (*server*) | [Bank](docs/reference/bank.md) |
| Being paid online | Square and PayPal, with fees, refunds and payouts (*server*) | [Connections](docs/reference/connections.md) |
| Accounts | A list of accounts of your own | [Accounts and entries](docs/reference/accounts.md) |
| Months | Closing for good. Opening balances from older books (*server*) | [Months](docs/reference/months.md) |
| Reports | Income statement, balance sheet, cash flow, aging, CSV and print | [Reports](docs/reference/reports.md) |
| Accounting software | Every entry to QuickBooks Online, Xero or NetSuite, once and unchanged (*server*) | [Connections](docs/reference/connections.md#accounting-software) |
| People | Owners, bookkeepers and viewers, invitations, authenticator codes (*server*) | [People and limits](docs/reference/people-and-limits.md) |

It works with the keyboard alone, on a phone, and in light and dark. See [Keys](docs/reference/keys.md).

## Built with the Azu Toolkit

The server is Crystal, from the database to the PDFs:

| Piece | What it does here |
|---|---|
| [Azu](https://github.com/azutoolkit/azu) | Every route with a typed request and answer, sign-in and roles, contracts on posting, and the OpenAPI document |
| [CQL](https://github.com/azutoolkit/cql) | Tables, migrations and queries on PostgreSQL |
| [JoobQ](https://github.com/azutoolkit/joobq) | Reading files, matching, mails, connections and the daily work, on Redis |

One route is one small file. This is all of the one that finalizes an invoice, from
[`finalize_endpoint.cr`](server/src/endpoints/invoices/finalize_endpoint.cr):

```crystal
module Northstar
  struct Invoices::FinalizeEndpoint
    include Azu::Endpoint(Invoices::TermsRequest, Azu::Response::Json(Invoices::ChangeResponse))
    include CommandEndpoint
    summary "Number an invoice and post it"
    post "/v1/invoices/:id/finalize"

    def call : Azu::Response::Json(Invoices::ChangeResponse)
      input = terms_request
      perform(input, Invoices::ChangeResponse) { |books, actor, now| Invoices::FinalizeService.new(books, actor, now).call(params["id"], input.revision, input.terms) }
    end
  end
end
```

`CommandEndpoint` lets in only people who keep the books, no agents, and makes repeating a request safe.

## How it fits together

```mermaid
flowchart LR
  person([Person]) --> web[Interface<br>Next.js]
  web --> server[Server<br>Azu and CQL]
  server --> pg[(PostgreSQL<br>keeps the books)]
  pg --- worker[Worker<br>JoobQ and CQL]
  worker --- redis[(Redis<br>carries work)]
  worker --> outside[Claude, mail,<br>payments, banks,<br>accounting software]
```

- **PostgreSQL is the truth.** Redis only carries numbers of rows, so an empty Redis delays work and loses none.
- **The rules exist twice**, in TypeScript so the screen answers at once, and in Crystal, which decides. 6,000 recorded commands hold both to
  the same answers. [How it is built](docs/explanation/how-it-is-built.md) says more.

## Run it for real

Three programs run behind Caddy, which gets the certificate: the server, the worker and the interface. You need PostgreSQL, Redis, a mail
server, and a key for Claude to read files. [In production](server/README.md#in-production) has the steps, and production refuses to
start when something unsafe is set, such as a database role that could switch the guards off.

## Documentation

- **New here?** [Getting started](docs/tutorials/getting-started.md).
- **Looking up a rule?** [Reference](docs/README.md#reference): who may do what, and what happens to the books.
- **Want the why?** [How it is built](docs/explanation/how-it-is-built.md).
- **Running it, or calling its API?** [The server](server/README.md).

## Status

Northstar is young. Read this before you put real books in it:

- **Not here yet:** deposits from older books, charging a card by itself for a repeating invoice, sales tax on deposits, and a second bank account.
- **Not done at all:** filing with the IRS (there are 1099 totals to file from), running payroll, and booking the cost of stock when it is sold or the wear of equipment. A company with
  stock or equipment therefore earns less than the income statement says, and the reports say so.
- **Connections are tested against stand-ins** that answer like Square, PayPal, Plaid, Mercury, QuickBooks, Xero and NetSuite, not
  yet with real accounts. Send one small payment first.
- **Paying through Plaid** works for one company per server: the one of whoever runs it.
- **United States only:** dollars, US bank files, and US banks through Plaid.
- **After restoring PostgreSQL from a backup, empty Redis as well.** It remembers work the restored database has not done yet.

## Contributing

Bug reports and pull requests are welcome. A rule is changed on both sides, in `src/ledger` and in `server/`, or on neither. Before you push:

```bash
npm run typecheck && npm run lint && npm test
```

[How it is built](docs/explanation/how-it-is-built.md#checks) has the browser tests, and [the server's README](server/README.md#checks) its own
checks. [CLAUDE.md](CLAUDE.md) has the conventions, for people and for coding agents.

## License

MIT, see [LICENSE](LICENSE).
