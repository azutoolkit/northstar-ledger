# Northstar server

Keeps the books in PostgreSQL. Crystal, [Azu](https://github.com/azutoolkit/azu) and
[CQL](https://github.com/azutoolkit/cql).

It needs Crystal 1.22.1 or newer and PostgreSQL with `btree_gist`, which comes with its standard extras (tested with
PostgreSQL 16).

```bash
shards install
cp .env.development.example .env   # then set DATABASE_URL to an empty database, and NORTHSTAR_SECRET
shards build
bin/northstar migrate
bin/northstar serve         # http://127.0.0.1:4000
bin/northstar work          # in a second terminal: reads bills and does what follows from changes; needs Redis 6.2+
```

A server that is being developed answers only this machine. For real books, see [In production](#in-production).

`bin/northstar check` compares every organization's journal with its invoices, bills and payments, and exits with 1 if
anything disagrees.

## Who guards what

| Promise | Kept by |
|---|---|
| Debits equal credits, no entry is empty, and nothing is added to one later | a trigger, checked when the transaction commits |
| Entries only go into an open period, and locking one waits for entries on their way | a trigger that locks the period's row |
| Posted entries and finished commands never change | a trigger that refuses UPDATE, DELETE and TRUNCATE |
| A key never stands for two different entries | `JournalPoster`, which refuses the second |
| An entry is reversed once, a key posts once, a vendor's bill number counts once | unique indexes |
| Two approvals are two people | the primary key of `proposal_approvals` |
| Nobody pays more than is owed, and a finalized invoice stays as it is | a check and a trigger |
| One organization never reaches another's rows | every key and foreign key starts with `org_id` |
| Who may decide what, and when | `src/services` and the rules in `src/ledger`, with contracts on posting and on what an invoice is owed |
| A payment, refund or payout of a service counts once | unique indexes on its name there |
| A locked month is never opened, changed or removed | a trigger |

The owner of a table can switch its triggers off, so in production the server refuses to run as one.

## Commands

Every change is one request: `POST /v1/proposals/:id/approve`, `PUT /v1/invoices/:id`, `POST /v1/bank-lines/:id/match`
and so on. `GET /v1/openapi.json` describes them all.

- The session says who is asking and whose books these are. The request cannot.
- `Idempotency-Key` is required. A repeat gets the first answer. The same key on a different request is refused.
- `revision` is the version you saw. If it has changed since, the answer is `409 stale`.
- A command is one transaction that first locks its organization, so commands of one organization run one at a time.
  That keeps entry numbers without gaps and limits one organization to as many commands as the database can run in a row.
- A refusal is `{"error": {"code", "message"}}` and leaves nothing behind.

## Reading

- `GET /v1/books` answers with the work that is open, whatever the rules look at to judge it, and every account's
  balance. It grows with open work, not with history.
- `GET /v1/entries`, `/v1/bills`, `/v1/invoices` and `/v1/bank-lines` go back to the first day, newest first, 50 rows at
  a time. `next` is the place of the last row: send it as `after`. `vendor` (bills
  and `/v1/vendor-credits`) or `customer` (invoices) leaves only those of one. What is posted meanwhile neither hides a row nor shows
  one twice.
- Each row comes with what belongs to it, and so does one document: `GET /v1/entries/:id` and the like.
- `GET /v1/activity` adds up what went through each revenue and expense account in this month and the five before.
- `GET /v1/aging?side=receivables&on=2026-11-30` (or `payables`) says what was left of every invoice, or of every bill and credit,
  on a day, beside what 1020 or 2010 held then. It adds up the journal by document, so the two always agree. What entries do not
  say is kept for it: when a credit was used and taken back (`vendor_credit_uses`), and which entry brought a payment back
  (`bill_payment_returns`).
- `GET /v1/vendor-totals?year=2026` says what was paid to each vendor in a year, by the day of the payment, and
  `GET /v1/vendors/:id/payments?year=2026` from which payments. Those that were taken back or came back are in neither.
- `POST /v1/search` with `{"q": "..."}` finds the newest few of everything that mentions a text. It changes nothing: the text is in
  the body because addresses end up in logs.

Balances are kept by triggers as entries are posted, and `northstar check` compares them with the lines they came from.

## Signing in

There is no sign-up page. `bin/northstar company:create "Harbor Coffee" "Ada Marsh" ada@harbor.example` makes a company
and emails its owner an invitation. `bin/northstar link ada@harbor.example` prints a link instead, for when mail does not
arrive.

- Passwords have at least 12 characters and at most 72 bytes, and are kept as bcrypt digests.
- A session is a random token in an `HttpOnly` cookie. The database holds its digest, so a session ends at once.
- Invitations work for 7 days and reset links for an hour, each once. A new password ends every session.
- Nobody learns whether an email address is known: not by signing in, not by asking for a link and how long that takes, and
  not by inviting it. An address belongs to one company from the moment its holder joins. Whoever is invited by a second one
  learns that when they use the link. Attempts are limited per address, per email, and for codes per person. Invitations are
  limited per company, and refused ones count.
- Codes from an authenticator app work once. Their secret is sealed with `NORTHSTAR_SECRET`.
- A change needs the header `X-Requested-With: northstar` and comes from the page's own origin.
- In production one door stands in front of the server and the interface: `deploy/Caddyfile`. It sends `/v1` straight here
  and says which address a visitor really has, so its own address has to be in `TRUSTED_PROXIES`. The interface passes
  nothing on, so without the door nobody can sign in. Only `next dev` forwards `/v1` itself.
- Guessing is slowed down for each email, for each address and for a whole IPv6 network. A browser somebody signed in with
  before has tries of its own, so strangers who guess at an email cannot lock its owner out there. From a new browser, the
  owner may have to wait a quarter of an hour.
- Passwords are hashed on threads of their own, so checking one holds up nobody else's request.
- Owners invite and remove people in **Settings**. Whoever is removed is out at once. Their name stays on what they
  did, and their approvals that still wait for a second one are taken back. Somebody who can get in always remains an owner. The people of a sample company cannot be changed.
- Everybody may change their own name, but not to one that is or was somebody else's here: approvals are shown by name.
- Every route names the least role it takes: owner, bookkeeper or viewer. Agents are refused on all of them.

## Work

`northstar work` does what nobody should wait for. PostgreSQL says what there is to do and what is done; Redis only
carries it.

- A change that needs work adds a row to `job_outbox` in its own transaction. The worker hands rows to JoobQ, and hands
  over again whatever is still open after ten minutes. An empty Redis delays work and loses none.
- Every step reads what is already done from PostgreSQL first, so one that runs twice changes nothing.
- After restoring PostgreSQL from a backup, Redis can stay as it is. Reading a bill starts a run under a new name each time.

**Adding a bill.** `POST /v1/documents` takes a PDF or an image (PNG or JPEG, up to 10 MB, known by its content and
not its name), or a bill as data. The worker reads it, proposes a bill, and posts it only if the evidence is complete
and the company allows that (`organizations.auto_post`, off by default). Otherwise it waits in the queue. The first bill
of a new vendor always waits, because its bank account has to be confirmed.

A bill as data has either the facts of a document, or `typed`: a mark of 8 to 64 letters, digits and hyphens that the interface makes for
each bill somebody types in. Such a bill has to be whole (an account on every line, lines that come to its amount), names its vendor by
`vendorId` or by name, and never posts by itself.

Files are read by Claude (`ANTHROPIC_API_KEY`; `ANTHROPIC_MODEL` picks another model). It is sent the file and nothing
else, has no tools, and its answer is checked as strictly as anybody's. What it thinks of its own certainty is not asked.
If it refuses a file, the API may have another model read it.

Claude also says whether a file is a bill or a credit, and suggests an account for each line of a new vendor's bill or of one whose last
bill was split. If the lines do not add up to the total, there is no split. A credit becomes a proposal of the kind `credit` and never posts by itself.

**Credits from vendors.** `POST /v1/vendor-credits` records one that was typed in. A credit debits 2010 and credits the account it was
bought on. Using it on a bill posts nothing, because both are in 2010: `vendor_credit_uses` holds what was used where, and
PostgreSQL refuses more than is left of the credit or owed on the bill. What the vendor pays out instead is a match of the bank line
(`refunded`). Above the limit a typed credit is for an owner, together with what was typed in for that vendor in the last 30 days, and so is a
bank line matched to typed credits. A credit that was used cannot be voided, nor a bill that has one on it.

**Uploading a contract.** `POST /v1/sales-documents` takes a contract, a quote, an order or an invoice in the same kinds of
files, for what a company bills its own customers. The worker has Claude read it (`jobs/sales_reading.cr`, at most two at a time),
with the same key and under the same rules as a bill: the file is all it is sent, and what the file says is a claim and never an
instruction. It lists payments, and nothing is made of them until somebody chooses: `POST /v1/sales-documents/:id/bill` makes a
draft of each chosen payment. A payment is on one invoice at a time, which PostgreSQL guards (`sales_document_payments`). It can be
billed again once that invoice is discarded or voided.

- Only US dollars, and only what the company sells: a file in which it is the buyer is refused, and belongs in the queue.
- Percentages become cents, and the last payment takes the rest. A fee without an end lists 12 payments,
  beginning with the current period, and later ones need an invoice of their own.
- Tax is on or off at the company's rate. Another rate, a discount, a missing date and one in a locked month are written on the draft.
  What does not add up, and a payment without an amount, is said beside the file.
- `GET /v1/sales-documents` says whether files can be read here (`canRead`), and lists those with something left to do or with a
  draft that leads back to them. `POST /v1/sales-documents/:id/dismiss` puts one away, and the same file again brings it back.
- When Claude is silent, the file is read again after 10 seconds, 30 seconds, 2 and 5 minutes. Then a person decides.

**Importing a statement.** `POST /v1/bank-lines/import` takes the CSV a bank offers for download, up to 2 MB. A file
with a row that cannot be read changes nothing, and neither does one whose amounts have no sign unless a column says
`Debit` or `Credit` for each of them. Lines the books already have are skipped, so overlapping exports are
safe. With `organizations.auto_match` on, the worker then matches new lines that have exactly one exact answer. It never
matches a line again that a person has undone.

**Opening balances.** `POST /v1/opening` is for owners. It takes what the company had and owed at the start of one of the
last 13 months: the bank balance, the open invoices, the unpaid bills and every other account. They are posted as one
entry of the type `OPENING`, which must balance. Old invoices keep their number as `reference`, and old bills count for
finding duplicates but not as evidence for automatic posting. `POST /v1/opening/take-back` reverses all of it on the same
day, until the month is locked or one of the documents was paid or credited. `POST /v1/opening/list` reads a CSV list of
invoices or bills and posts nothing.

**Invoices for customers.** `POST /v1/invoices/:id/send` mails a finalized invoice, with a link and a PDF, at most 50 times
in 15 minutes for one company. The token of a link is only kept sealed and as a digest, and it is in the part of the address
after `#`, which browsers never send. `POST /v1/invoices/:id/link` makes a new one, and the old one stops working.
`/v1/shared-invoices` answers whoever has a link, without a session, and nothing but that invoice.
`src/pdfs/pdf.cr` writes the PDFs itself, with the fonts in `src/pdfs/fonts`. A sample company sends no mail.

**Deposits.** Account 2300 holds what customers paid ahead, and only the documents of deposits move it: the daily round and **Close**
compare the two. Taking a deposit and paying it back are matches of a bank line (`POST /v1/bank-lines/:id/match`),
`POST /v1/deposits/:id/uses` puts one on an invoice. A request (`/v1/deposit-requests`) has the same link, page, PDF and payment page
as an invoice, with a token of its own, and posts nothing until it is paid. The migration that brings 2300 gives it to every company, and an own
account called "Customer Deposits" keeps its name.

**Repeating invoices.** The worker plans each day as a row of the outbox whose key holds the day, and PostgreSQL refuses a second
invoice for one. One that is sent by itself goes through the same services as one that a person sends, in the name of whoever
allowed it, and counts for the same limit of mails.

**Statements.** `GET /v1/customers/:id/statement?from=&to=` reads the journal of receivables for one customer, for 366 days at most, and
`/pdf` is the same on paper. `POST /v1/customers/:id/statement/send` mails it, and counts for the same limit as invoices. Nothing else sends one. The
mail is written when it leaves, so it shows the books of that moment.

**Paying online.** A company connects its own accounts, and no money passes through Northstar.

- *Square* is one click. Whoever runs this server registers one application at Square (`SQUARE_APP_ID`, `SQUARE_APP_SECRET`) with
  `NORTHSTAR_URL/connect` as its redirect URL. *PayPal* takes the client ID and secret of an app the company makes itself. Keys
  are sealed for one company and one service, never shown again, and deleted when the company disconnects.
- `POST /v1/shared-invoices/pay` opens a page at the service for the whole amount due. An invoice that is changed, paid or
  voided closes it. PayPal's pages cannot be closed, but there the money moves only when Northstar collects it, and it does not
  collect what is no longer owed.
- Neither service calls this server. The worker asks after 10 seconds, then less and less often until the page is paid or over,
  and every hour for refunds, fees and payouts. So nothing has to be reachable, there is nothing to forge, and a missed answer
  is asked for again. A payment may show some minutes later, and a refund an hour.
- What a service tells is unique by its name there, so asking twice writes once. No lock is held while a service is asked.
- *PayPal has no payouts*, only a balance. A withdrawal is taken to hold everything since the one before, and the rest goes
  into the next. It is read four hours later, because PayPal may take three to list something, and once the ones before it are
  certain. Withdrawals are matched to the bank in order.
- *Disconnecting* closes the open pages. If one could not be closed, the owner is told, and what was paid there is found when the
  same account is connected again. That is also how to change the location of a Square account. Square's access is given back
  unless another company here uses the same account.
- To try it with play money, set `PAYMENTS_SANDBOX=true` and use sandbox accounts. Production refuses to start with it on, or
  with an application whose ID begins with `sandbox-`.
- The server and the worker need the same `NORTHSTAR_SECRET`. Without one, each makes up its own while developing, and a
  connection shows as broken.

**A bank account.** One at a time, checking or savings in US dollars. Its lines go through the same matching as those of a file.

- *Plaid* reaches most banks. Whoever runs this server has the account there (`PLAID_CLIENT_ID`, `PLAID_SECRET`), and Plaid
  charges them every month for each connected bank. Somebody signs in at their bank on Plaid's page. The browser brings back
  only our own word for that visit, and the server asks Plaid what came of it. *Mercury* takes a token that somebody makes
  there. `Read Only` is enough, and Northstar never writes there.
- The worker asks every hour, and `POST /v1/connections/:service/refresh` asks at once. Plaid itself asks a bank only a few times
  a day. Lines that are pending wait until they settle.
- Lines count from the opening balances on, or from 14 days before the last line in the books. Without either, the owner chooses.
- *Nothing counts twice.* A line is known by its name at the bank (`bank_links`). Names change when a bank is connected
  again, and files have none, so a line with an unknown name is first compared with those that have no name there: the same
  amount, at most 4 days apart, one to one, the nearest first. Two different payments that are this alike, of which only one was in the books, are
  told apart by their number and not by who paid. After a bank is disconnected, a file that begins just after such a payment may
  lose one of them this way. The balance the bank gives, beside its lines here, shows it.
- Opening balances may come later than the bank. It is then read again from their day on.
- *No line is removed.* If the bank takes one back, or changes its amount, an opposite line comes in. Two that nobody
  matched cancel each other out without an entry. If the first was matched, a person decides.
  A payment from a file that Mercury calls failed before it was ever read there stays: Mercury does not say whether the return
  has a line of its own.
- A line in a locked month counts from the first open day, and its text names the real one.
- When a bank wants a new sign-in, or Mercury refuses the token, the owners get a mail and reading stops until somebody connects
  again. It then goes on where it was.
- *Disconnecting* deletes the keys here. A sign-in at Plaid costs money until it is removed there, so its key stays sealed in
  `accesses_ending` until Plaid confirms the end, and the worker asks every hour. A token of Mercury has to be deleted at Mercury.
- `PAYMENTS_SANDBOX=true` means the sandboxes of Plaid and Mercury too.

**1099.** `PUT /v1/vendors/:id/tax` says which form a vendor gets. Their tax number comes through `PUT /v1/vendors/:id/tax-number`,
which is no command, because a command keeps what it was sent. It is sealed for this company and vendor in `vendor_tax_numbers`. Only its last
four digits leave the server, except in `POST /v1/vendor-tax-files`: an owner's password, and the code of their authenticator app if
they use one, get the list of a year with full numbers. `vendor_tax_files` holds who took one and when, `vendor_tax_changes` who entered
or removed a number, and nobody can change either. The numbers open only with the `NORTHSTAR_SECRET` they were sealed with: keep a copy of it
apart from the backups of the database, or every number has to be entered again. The limit of
each year is in `queries/books/vendor_paid.cr` and `src/ledger/vendor-tax.ts`: add the next one once the IRS has published it.

**Paying vendors.** `POST /v1/payment-runs` prepares a payment, and `/release`, `/cancel` and `/confirm` follow. They are commands, and
the code of an authenticator app comes in the header `X-Northstar-Code`, because a command keeps what it was sent. Inviting somebody,
changing what they may do and changing the limit take one too. **Whoever has no authenticator app is asked for nothing**, so
everybody who may release payments should turn it on.

- *Bank details* (`/v1/vendors/:id/account`) are no command, for the same reason. Numbers are sealed, and only the last four
  digits leave the server. Confirming takes the routing and the account number, with five tries in 15 minutes.
- *A bank file* is written when a payment is released, for the next banking day, and kept sealed. An owner sets it up with the
  numbers their bank gives them (`/v1/bank-file`). Banks differ, so ask yours to test one before it is used.
- *Plaid Transfer* pays from money at Plaid that belongs to whoever has the Plaid account. So it is for one company, whose number is
  in `PLAID_TRANSFER_COMPANY`: `northstar companies` lists them. Before that works,
  - apply for Transfer at Plaid, which takes a contract of its own,
  - ask Plaid to turn on `/transfer/migrate_account`, which lets a vendor be paid by account number, and
  - tell your bank to let Plaid collect money from your account. Plaid gives you the originator ID.
- *Nothing is paid twice.* The worker writes each payment down before it asks Plaid. A permission makes one payment, however often
  it is used, and one without an answer is looked for first. After an hour nothing is sent again by itself: the
  payment is given up if Plaid does not know it, and somebody may prepare it again. A bill is in one open payment at most, which
  PostgreSQL guards.
- Money moves from the bank to Plaid once for each payment. If it does not arrive, a person has to look.
- The worker asks Plaid what is new every two minutes while something is open, and every half hour otherwise. No webhook is
  needed. A payment that comes back days later puts its bill back. Money moved in Plaid's dashboard is written down. Payments made
  and fees taken there are not, and show as a difference on the page after a day. What lay there before shows at once. An owner says
  what it was (`POST /v1/plaid-money/explain`), which posts it.
- *Not tried with a real bank or a real Plaid account yet.* Send one small payment first. `PAYMENTS_SANDBOX=true` asks Plaid's sandbox.

**Accounting export.** One way: entries go out, nothing comes in. One of QuickBooks Online, Xero and NetSuite at a time.

- *QuickBooks* and *Xero* are one click. Whoever runs this server registers an application at each (`QUICKBOOKS_APP_ID`,
  `QUICKBOOKS_APP_SECRET`, `XERO_APP_ID`, `XERO_APP_SECRET`) with `NORTHSTAR_URL/connect` as redirect URL. *NetSuite* takes a
  certificate made here, for one company. Its private key never leaves the server, and it ends after two years: owners get a mail
  30 days before. Only addresses at `suitetalk.api.netsuite.com` are asked.
- Each account gets one there, and an owner starts the export with a first month. That can later only move to an
  earlier one. Opening balances stay out unless somebody asks for them. Accounts that need a customer, a vendor or a bank
  statement there cannot be chosen, with the reason beside them. Books there must be in US dollars.
- *Each entry goes once.* It is written down in `exported_entries` before it is asked for, and carries a mark there. If an
  answer is lost, the worker first looks for the mark, ten minutes later, and sends again only if it is not there.
- Entries that need an account without a counterpart, such as one an owner added, wait until somebody chooses it.
- *A refused entry waits* with the reason, and later ones go on. After 25 refusals in a row there is a pause of five minutes.
  `POST /v1/export/retry` sends it again. Dates are never moved. An entry that takes back another waits for that one, and both go
  to the same accounts.
- What was posted after the start and does not go, because of its date or because it is about opening balances that stay out, is
  counted on the page. Somebody has to enter it there.
- The worker looks every two minutes, and at once after a start or another try. One worker at a time holds an export. "Too many
  requests" waits as long as the service says: with 1,000 calls a day at Xero, many years of entries take days.
- Disconnecting and connecting the same company there goes on where it stopped. Another company there is a new export.
- `GET /v1/entries/file?from=&to=` answers the journal as CSV, for a year at most, also without a connection.
- *Not tried against the real services yet.* The addresses and answers come from their documentation and libraries, and the specs
  and browser tests use stand-ins. `PAYMENTS_SANDBOX=true` asks Intuit's sandbox; Xero has a demo company instead.

**Accounts.** Every company starts with the same ones, in `src/ledger/accounts.cr`. The rules name those by their numbers.

- `POST /v1/accounts` adds one, `PUT /v1/accounts/:code` renames, retires or brings back, and `DELETE /v1/accounts/:code` removes one
  that no entry, bill or invoice names. All three are for owners.
- PostgreSQL keeps the number, the kind and the purpose (lasting asset, or loan), whatever a program does. The number has to fit the kind.
- When Claude reads a bill, it is told the numbers and names of the accounts a bill can be charged to. It gets nothing else from the books.
- An account that is retired and was never used asks for no counterpart in an export, except Retained Earnings, which
  takes the profit of earlier years there.
- The invoice a customer opens names no account (`PaperItem`).

**Closing a month.** `POST /v1/periods/:start/lock` is for owners, one month after the other, once the month is over. It
is refused while the ledger and its documents disagree, and it cannot be taken back: corrections go into a later month.

**Every day** after 13:00 UTC, each company gets one round. It opens the months of the coming year and compares the
ledger with its documents: owners get an email if these disagree. With `organizations.send_reminders` on, customers hear
3, 14 and 30 days after an invoice was due, and approvers about bills that have waited more than two days. Sample
companies stand still in time and get no rounds.

Whether a mail is still true is asked again just before it goes out. If the worker dies between handing a mail over and
noting that, the mail is sent twice.

## Sample companies

With `NORTHSTAR_SAMPLE=true`, `POST /v1/sample` creates a company and signs in whoever asked. They may act as anyone in
it. Production refuses to start with it on.

## In production

Three programs run behind one door: this server, the worker and the interface, with Caddy in front.

1. As a superuser, make two roles and a database. The first owns the tables, the second is the server's:
   ```sql
   CREATE ROLE northstar_owner LOGIN PASSWORD '...';
   CREATE ROLE northstar_server LOGIN PASSWORD '...';
   CREATE DATABASE northstar OWNER northstar_owner;
   \c northstar
   CREATE EXTENSION btree_gist;
   ```
2. Copy `.env.example` to `.env`, fill it in, and let nobody else read it: `chmod 600 .env`.
3. `bin/northstar migrate` brings the tables up to date and gives the server's role what it needs, and no more. Run it with
   every new version, before the server starts. `MIGRATION_DATABASE_URL` is of no use to anything else, so it can be kept
   away from the machine that serves.
4. Start `bin/northstar serve` and `bin/northstar work`.
5. Build the interface with `NEXT_PUBLIC_BOOKS=server npm run build`, and start it with `npm start -- -H 127.0.0.1`.
6. Start Caddy with `deploy/Caddyfile`: `NORTHSTAR_SITE=books.example.com caddy run --config deploy/Caddyfile`. It gets the
   certificate by itself.

Production refuses to start as the owner of the tables or a superuser, with sample companies on, without
`NORTHSTAR_SECRET`, with payments set to a sandbox, and for the worker without a mail server, a sender (`MAIL_FROM`), an `https://` address for links
(`NORTHSTAR_URL`) or a password for Redis. If `CRYSTAL_ENV` is missing, the server answers only this machine, and refuses to
start when `NORTHSTAR_URL` is a real address.

The database should hold nothing else: `migrate` takes away everybody's right to make temporary tables in it.

Redis carries numbers of rows and never what they say. Still, give it a password and keep it off the network.

## Structure

The folders and names follow Azu's own projects: `Northstar::Invoices::SendEndpoint` is in
`src/endpoints/invoices/send_endpoint.cr`, and the same name leads to its request, its service and its answer.
[`CLAUDE.md`](../CLAUDE.md) has the conventions, and says where this server differs from them and why.

| Folder | What it holds |
|---|---|
| `src/endpoints` | One route per file |
| `src/requests`, `src/responses` | What a route takes and what it answers |
| `src/services` | What happens to the books, one command per file |
| `src/models` | The values, and `Books`, which reads and writes them under the company's lock |
| `src/models/records` | A CQL model for every table |
| `src/queries` | The SQL that stays SQL |
| `src/ledger` | Rules that need no database: money, accounts, posting, matching, assessing |
| `src/jobs`, `src/worker.cr` | The outbox, and what the worker does |
| `src/mailers`, `src/pdfs` | Mails and invoices on paper |
| `src/middleware`, `src/initializers` | Cookies, and how the database, sign-in and the queue are set up |
| `src/db` | Tables, migrations, and what the server's role may do |
| `src/safety.cr` | What has to be true before anything starts |

### What stays SQL

`spec/records_spec.cr` refuses SQL anywhere else but in `src/db` and in the health check.

| In `src/queries` | Why |
|---|---|
| `books/aging`, `customer_account`, `vendor_paid`, `totals`, `activity` | Reports of several unions and conditional sums, held line by line to their twins in `src/ledger` of the interface |
| `books/check_service` | It checks the books, so it shares nothing with what writes them |
| `books/selection` | Many small conditions with lists of ids. As one array each stays one statement, however long the list |
| `books/history`, `books/search` | Pages cut by a row comparison in `COLLATE "C"`, and `strpos`, written for their indexes |
| `look_alikes`, `alongside` | Compare with `plain_number()`, a function of the database, and add up with conditions |
| `vendor_history` | The newest bill by `COLLATE "C"`, as the interface sorts, and a sum over credits and their entries |
| `bank_links` | `unnest` and `LATERAL` over many lines at once, and `plain_words()` for what a line usually is |
| `payment_runs`, `openings` | Conditions over several tables, and moving totals inside one statement |
| `accounts` | Accounts named inside JSON |
| `exports` | Which entries go: one shared part behind seven questions |
| `journal_lines` | Gives a year of lines one by one. A record's `all` would keep them all |
| `work` | `now() +` a wait is PostgreSQL's clock, and one statement adds work for every company |
| `sign_in`, `sales_files` | `RETURNING` from a DELETE or UPDATE, and counting in an upsert: two at once must not both get through |

## Checks

The specs need a database and a Redis of their own. They leave their sample companies in the first and empty the second.
`shards build` first: some of them start and kill `bin/northstar work`.

```bash
crystal tool format --check src spec
crystal run lib/ameba/bin/ameba.cr -- src spec
TEST_DATABASE_URL=postgres://northstar@127.0.0.1:5432/northstar_test TEST_REDIS_URL=redis://127.0.0.1:6379/1 crystal spec
```

`azu.contracts.lock` lists what the server promises: contracts, request rules and the API. A spec fails when one changes;
`UPDATE_LOCK=1 crystal spec spec/contracts_spec.cr` accepts the change, and the diff shows what it was.

If a program dies at start with `undefined symbol: environ`, install `lld` and set `CC="cc -fuse-ld=lld"`.
