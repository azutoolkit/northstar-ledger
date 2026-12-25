---
description: "The folders of the interface, how it stays instant, and how its rules and the server's are kept the same."
---

# How it is built

The interface (Next.js) is in `src/`, the server (Crystal, with Azu, CQL and JoobQ) in `server/`. The rules exist twice: in the
interface, so an answer is instant, and on the server, which decides.

## Structure

| Folder | What it holds | May import |
|---|---|---|
| `src/ledger` | The rules, as pure functions | nothing |
| `src/ui` | Buttons, sheets, toasts and theme | nothing |
| `src/data` | The client, sample books and hooks | `ledger` |
| `src/features` | Queue, ledger, accounts, bills, vendors, invoices, customers, bank, close, settings, signing in, command palette, shell | all of the above |
| `src/app` | Routes | features |

ESLint enforces the table and refuses `any`. The folders of the server are in
[its README](https://github.com/azutoolkit/northstar-ledger/blob/main/server/README.md#structure).

A decision shows at once: the screen is the confirmed books with every unconfirmed command applied on top. When one
fails it leaves the pile, so there is nothing to roll back, and trying again reuses the same key and cannot post twice.

## The two clients

`src/data/client.ts` is all the interface asks of whoever keeps the books. `mock-client.ts` answers from the browser,
`http-client.ts` from the server. The rules in `src/ledger` make an answer instant; the server applies its own copy and
decides. `src/data/server-fixtures.test.ts` writes 3,900 commands with the answers this side gives, and the server's specs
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

The browser tests run against whichever client was built. To run them against the server:

- Build with `NEXT_PUBLIC_BOOKS=server`, and set `NORTHSTAR_API_URL` for the tests. `tests/front-door.mjs` stands in for Caddy.
- Leave the server and its worker running, both with the same `NORTHSTAR_SECRET`, and with `TRIES_PER_ADDRESS=2000`,
  `MAIL_FROM=books@northstar.example`, `ANTHROPIC_API_KEY=any` and `ANTHROPIC_BASE_URL=http://127.0.0.1:4180`.
- Start the stand-ins. Each says at its top which variables it needs.

| Stand-in | Answers instead of |
|---|---|
| `node tests/stand-in-reader.mjs` | Claude |
| `node tests/stand-in-payments.mjs` | Square, PayPal, Plaid and Mercury |
| `node tests/stand-in-ledgers.mjs` | QuickBooks, Xero and NetSuite |

The server's own checks are in [its README](https://github.com/azutoolkit/northstar-ledger/blob/main/server/README.md#checks).

## See also

- [Getting started](../tutorials/getting-started.md)
- [The server](https://github.com/azutoolkit/northstar-ledger/blob/main/server/README.md)
