# Northstar server

Keeps the books in PostgreSQL. Crystal, [Azu](https://github.com/azutoolkit/azu) and
[CQL](https://github.com/azutoolkit/cql).

It needs Crystal 1.22.1 or newer and PostgreSQL with `btree_gist`, which comes with its standard extras (tested with
PostgreSQL 16).

```bash
shards install
cp .env.example .env        # then set DATABASE_URL to an empty database, and NORTHSTAR_SECRET
shards build
bin/northstar migrate
bin/northstar serve         # http://127.0.0.1:4000
bin/northstar work          # in a second terminal: reads bills and does what follows from changes; needs Redis 6.2+
```

`bin/northstar check` compares every organization's journal with its invoices, bills and payments, and exits with 1 if
anything disagrees.

## Who guards what

| Promise | Kept by |
|---|---|
| Debits equal credits, no entry is empty, and nothing is added to one later | a trigger, checked when the transaction commits |
| Entries only go into an open period, and locking one waits for entries on their way | a trigger that locks the period's row |
| Posted entries and finished commands never change | a trigger that refuses UPDATE, DELETE and TRUNCATE |
| An entry is reversed once, a key posts once, a vendor's bill number counts once | unique indexes |
| Two approvals are two people | the primary key of `proposal_approvals` |
| Nobody pays more than is owed, and a finalized invoice stays as it is | a check and a trigger |
| One organization never reaches another's rows | every key and foreign key starts with `org_id` |
| Who may decide what, and when | `src/ledger`, with contracts on posting and on what an invoice is owed |

A superuser can switch triggers off, so run the server as a role that does not own the tables.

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
  a time. `next` is the place of the last row: send it as `after`. What is posted meanwhile neither hides a row nor shows
  one twice.
- Each row comes with what belongs to it, and so does one document: `GET /v1/entries/:id` and the like.
- `GET /v1/search?q=` finds the newest few of everything that mentions a text.

Balances are kept by triggers as entries are posted, and `northstar check` compares them with the lines they came from.

## Signing in

There is no sign-up page. `bin/northstar company:create "Harbor Coffee" "Ada Marsh" ada@harbor.example` makes a company
and emails its owner an invitation. `bin/northstar link ada@harbor.example` prints a link instead, for when mail does not
arrive.

- Passwords have at least 12 characters and at most 72 bytes, and are kept as bcrypt digests.
- A session is a random token in an `HttpOnly` cookie. The database holds its digest, so a session ends at once.
- Invitations work for 7 days and reset links for an hour, each once. A new password ends every session.
- Signing in and asking for a link never say whether an email address is known. Inviting does: an address belongs to one
  company, so an owner learns that one is taken. Attempts are limited per address, per email, and for codes per person.
- Codes from an authenticator app work once. Their secret is sealed with `NORTHSTAR_SECRET`.
- A change needs the header `X-Requested-With: northstar` and comes from the page's own origin. The interface forwards
  `/v1`, so its address has to be in `TRUSTED_PROXIES`.
- **Put a proxy in front of the interface** that adds the visitor's address to `X-Forwarded-For`. Next.js passes that
  header on as it came: without such a proxy, visitors can claim any address or all count as one, and the limits per
  address mean nothing.
- Passwords are hashed on threads of their own, so checking one holds up nobody else's request.
- Owners invite and remove people in **Settings**. Whoever is removed is out at once. Their name stays on what they
  did, and their approvals that still wait for a second one are taken back. Somebody who can get in always remains an owner. The people of a sample company cannot be changed.
- Every route names the least role it takes: owner, bookkeeper or viewer. Agents are refused on all of them.

## Work

`northstar work` does what nobody should wait for. PostgreSQL says what there is to do and what is done; Redis only
carries it.

After restoring PostgreSQL from a backup, empty Redis as well: it remembers work the restored database has not done yet.

- A change that needs work adds a row to `job_outbox` in its own transaction. The worker hands rows to JoobQ, and hands
  over again whatever is still open after ten minutes. An empty Redis delays work and loses none.
- Every step reads what is already done from PostgreSQL first, so one that runs twice changes nothing.

**Adding a bill.** `POST /v1/documents` takes a PDF or an image (PNG or JPEG, up to 10 MB, known by its content and
not its name), or a bill as data. The worker reads it, proposes a bill, and posts it only if the evidence is complete
and the company allows that (`organizations.auto_post`, off by default). Otherwise it waits in the queue. The first bill
of a new vendor always waits, because its bank account has to be confirmed.

Files are read by Claude (`ANTHROPIC_API_KEY`; `ANTHROPIC_MODEL` picks another model). It is sent the file and nothing
else, has no tools, and its answer is checked as strictly as anybody's. What it thinks of its own certainty is not asked.
If it refuses a file, the API may have another model read it.

**Importing a statement.** `POST /v1/bank-lines/import` takes the CSV a bank offers for download, up to 2 MB. A file
with a row that cannot be read changes nothing. Lines the books already have are skipped, so overlapping exports are
safe. With `organizations.auto_match` on, the worker then matches new lines that have exactly one exact answer. It never
matches a line again that a person has undone.

**Opening balances.** `POST /v1/opening` is for owners. It takes what the company had and owed at the start of one of the
last 13 months: the bank balance, the open invoices, the unpaid bills and every other account. They are posted as one
entry of the type `OPENING`, which must balance. Old invoices keep their number as `reference`, and old bills count for
finding duplicates but not as evidence for automatic posting. `POST /v1/opening/take-back` reverses all of it on the same
day, until the month is locked or one of the documents was paid or credited. `POST /v1/opening/list` reads a CSV list of
invoices or bills and posts nothing.

**Closing a month.** `POST /v1/periods/:start/lock` is for owners, one month after the other, once the month is over. It
is refused while the ledger and its documents disagree, and it cannot be taken back: corrections go into a later month.

**Every day** after 13:00 UTC, each company gets one round. It opens the months of the coming year and compares the
ledger with its documents. With `organizations.send_reminders` on, it also emails customers 3, 14 and 30 days after an
invoice was due, approvers about bills that have waited more than two days, and owners if the ledger and the documents
disagree. Sample companies stand still in time and get no rounds.

Whether a mail is still true is asked again just before it goes out. If the worker dies between handing a mail over and
noting that, the mail is sent twice.

## Sample companies

With `NORTHSTAR_SAMPLE=true`, `POST /v1/sample` creates a company and signs in whoever asked. They may act as anyone in
it. Production refuses to start with it on.

## Structure

| Folder | What it holds |
|---|---|
| `src/ledger` | The rules and the values they work on |
| `src/db` | Tables, migrations, reading and writing, the ledger check |
| `src/http` | Requests and endpoints |
| `src/work` | The outbox, the worker and what it does |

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
