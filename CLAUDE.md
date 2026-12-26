@AGENTS.md

# Northstar Ledger

The books of small companies: agents prepare, people decide, PostgreSQL guards. The interface (Next.js) is in `src/`, the
server (Crystal: Azu, CQL, JoobQ) in `server/`. The rules exist twice, in `src/ledger` and in `server/`, and
`server/spec/fixtures/walks.json` holds both to the same answers: change a rule on both sides, or on neither.

## Where things are in `server/src`

Names follow the Azu CLI: `Northstar::<Plural>::<Action><Layer>` in `src/<layer>s/<plural>/<action>_<layer>.cr`.

| Layer | Example | File |
|---|---|---|
| Endpoint | `Invoices::FinalizeEndpoint` | `endpoints/invoices/finalize_endpoint.cr` |
| Request | `Invoices::TermsRequest` | `requests/invoices/terms_request.cr` |
| Service | `Invoices::FinalizeService` | `services/invoices/finalize_service.cr` |
| Response | `Invoices::ChangeResponse` | `responses/invoices/change_response.cr` |
| Model | `Invoice` | `models/invoice.cr` |

- Actions are `Index`, `Show`, `Create`, `Update` and `Destroy` where the route is that plain, otherwise the route's own verb.
- One main type per file. Small types that only make sense together stay together, such as `BankMatch` and its kinds.
- An endpoint has one request type and one response type. Several routes may share either.
- A type that several resources use has no plural and lies in the folder of its layer: `RevisionRequest`, `FileResponse`.
- What the services of one resource share is a module beside them (`Invoices::Changing`). What a whole layer shares is in
  its `concerns/`.
- `northstar.cr` loads the layers in order. A file requires another one only if that has to be there first.

| Folder | What it holds |
|---|---|
| `ledger/` | Rules that need no database, and the twins of `src/ledger/*.ts` |
| `models/` | Values, and `Books`: reading and writing one company's books under its lock |
| `services/connections/` | `Provider`, what every service can do; `PaymentProvider`, `Bank` and `AccountingProvider`; one file for each service |
| `services/security/` | Sessions, links, passwords, codes, sealing, counting attempts |
| `jobs/` | The outbox and what the worker does; `worker.cr` is the process |
| `mailers/`, `pdfs/` | Mails, and invoices on paper |
| `middleware/`, `initializers/` | Cookies; setting up the database, sign-in and the queue |
| `db/` | Tables, migrations, the rights of the server's role, the sample books |
| `main.cr`, `safety.cr` | The commands, and what has to be true before anything starts |

## Where this differs from a generated project, on purpose

- **Every change is one command.** An endpoint includes `CommandEndpoint` or `OwnerCommandEndpoint` and calls `perform`, which
  asks for an `Idempotency-Key`, locks the company, and keeps the answer. The service gets the locked books:
  `Invoices::VoidService.new(books, actor, now).call(id, revision)`. Commands answer 200, whatever they create.
- **Values are what the server answers, records are the tables.** `Bill` is a value, `Records::Bill` the CQL model of its table, and
  reads end in a value: `Records::Bill.of(org_id).where(id: id).first(as: Bill)`. Commands write through `Books`.
- **A record is reached through its company:** `of` and `among` (a list of ids) to read, `add`, `add_all`, `add_new` and `put` to insert,
  `change` for one UPDATE, `remove` for one DELETE. Never `save!`, `create!` or a relation's `update_all`: they work without the lock and the revision, or for every
  company. What was posted only has `of` and `add`. A look-up without a company, by a digest, is a method of its record. For one
  column write `of(org_id).query.select(:id)`: without `query`, CQL 1.2 takes `id` for `org_id`. `spec/records_spec.cr` and
  `spec/support/company_guard.cr` check all this.
- **SQL that CQL cannot say clearly is in `src/queries`,** through `Queries`, with the company as `$1`. `server/README.md` lists it with
  the reasons. Add to both or to neither.
- **Posted entries are never changed or removed.** A correction is a new entry. Keys and foreign keys start with `org_id`.
- **What moves 1020 or 2010 has to be found by the aging report.** `Books::AgingReport` adds up entries by their source. One whose
  source is not its invoice, bill or credit needs a part of its own there and in `src/ledger/aging.ts`, and a spec.
- **Work goes through `Outbox.add`, in the transaction of the change.** Never `enqueue` a job from a request.
- **Connecting a service and paying an invoice are not commands.** A command keeps its request and its answer, and these hold keys
  and addresses to pay at. `ConnectingEndpoint` and `SharedInvoices::PayEndpoint` do without a key.
- **Bank lines from a service come in through `BankLines::ReceiveService` only.** It knows them by `bank_links` and recognizes those
  from files. A line is never removed or changed in amount: `takes_back` adds the opposite.
- **An access that costs money ends through `LettingGo`,** in the transaction that ends the connection.
- **Entries go out through `Exports::SendService` only.** It writes each down before it asks, and looks for the mark there before it
  sends one a second time. Refused is not lost: only a service that said no makes an entry `REFUSED`.
- **Money leaves in two ways only.** `PaymentRuns::ReleaseService` writes a bank file, once. `Transfers::SendService` asks Plaid, after
  `Transfers::NoteService` has written the payment down, and looks for it there before it asks a second time. The order in
  `Transfers::RunService` is part of that: what has no answer comes before the news, or a payment that came back would be missed.
- **Account numbers are never in a command, an answer, a log or a mail.** `VendorAccounts` and `BankFiles` do without a key, and codes
  come in a header.
- **What a stolen session must not be enough for goes through `SecondStep`:** releasing, inviting, changing what somebody may do, and
  the limit. It forgets wrong codes only after a right one, never because a command was repeated.
- **Keys that change with each renewal** are renewed through `Connections::FreshKeys`, which lets one worker do it and saves them first.
- **A payment of an uploaded contract becomes a draft through `SalesDocuments::BillService` only,** which writes down which invoice it
  is on. What was read from the file stays as it was read.
- **Never ask a service while the books are locked.** Ask first, then write under the lock, and look there whether it is still true.
  `Outbox.perform` runs a whole job in one transaction, so a job that asks a service goes through `Outbox.attend`: no
  transaction, it may run twice, and its block answers when to run again, or nil when it is done.
- **Do not run `azu db:migrate` or `azu generate scaffold`, `model` or `migration` here.** The first rewrites `db/schema.cr`
  and skips `Grants`. Write a migration and its table in `db/schema.cr` by hand, and apply it with `northstar migrate`.
- **Migrations are in CQL's DSL,** and `spec/schema_spec.cr` holds `db/schema.cr` against what they make. SQL stays for functions,
  triggers, grants and moved data. Three things to know: `text` needs `sql_type: :text`, checks and keys get a `name:`, and what
  `add_column` cannot do is in `db/columns.cr`. In specs and commands call `Northstar.migrate`, not the migrator: a migration
  changes the declarations that queries use.
- **Every route names the least role it takes, and refuses agents.** A `public!` route counts attempts first (`Attempts.count`).
- **Secrets** come from `Azu::Env` and are stored with `Sealed`, or only as a digest. They are never logged.
- Nothing requires `azu/dev`.

## Names that outlive a version

Do not rename these with a type: the steps of `BillIntake`, the names of services (`square`, `paypal`, `plaid`, `mercury`, `quickbooks`, `xero`, `netsuite`), the queue `northstar`,
the `kind` and `key` of outbox rows, what `Sealed` seals for, the marks that sent entries carry (`ExportMark`: change one, and
entries go twice), the fields of answers (a repeated command gets the stored one), what Plaid and the bank see of a payment (its keys, `NS` and its number,
the numbers in a bank file), the ids of payments (`paid-<run>-<bill>`), and migrations.
`spec/moving_spec.cr` holds the steps, stored answers and the guards of every route.

## Before you say it is done

- In `server/`: `shards build`, the specs, `crystal tool format --check src spec`, and Ameba. `server/README.md` has the commands.
- A company has its own list of accounts. Ask `@books.chart` (`books.accounts` in the interface) for a name or whether an account may be
  chosen. Only what follows from the number itself is on `Chart`. Never put a new account in `Chart::SYSTEM` without a migration that
  gives it to every company, also to one that has used the number or the name.
- What the program does for people is written down once, on its page in `docs/reference`, and a new page goes into `docs/SUMMARY.md` and `docs/README.md`.
  How the server does it is in `server/README.md`. The root `README.md` only introduces and links.
- `azu.contracts.lock` changes only when a promise does. Say so in the pull request, with the names that changed.
- In the root: `npx vitest run`, `npx tsc --noEmit`, `npx eslint .`, and Playwright both without a server and against one.
