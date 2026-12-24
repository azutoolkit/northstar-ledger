# Northstar Ledger

Agents prepare the entries, a person decides, and only balanced entries are posted. This is the interface, running on
sample books for a made-up coffee company. Nothing leaves the browser.

```bash
npm install
npm run dev     # http://localhost:3000
```

The name at the bottom left opens the sample settings: act as another person (large bills need two), change the theme,
simulate an outage, or start over. The clock is fixed at December 24, 2026, so the sample always reads the same.

## Rules

- Money is whole cents. An entry needs equal debits and credits and an open period.
- A posted entry never changes. Undoing an approval posts a reversing entry.
- A duplicate can only be rejected. A changed bank account needs a call to the vendor. A closed period needs another
  posting date.
- Up to 1,000.00 with a score of 90 or more is posted automatically. Above 10,000.00 two people must approve.
- The score comes from the evidence in the books, never from the agent's own claim.

## Keys

`J` `K` move, `Enter` opens, `A` approves, `E` edits, `R` rejects, `Z` undoes, `1` `2` `3` change screen,
`Cmd` or `Ctrl` + `K` searches, `?` lists them all.

## Structure

| Folder | What it holds | May import |
|---|---|---|
| `src/ledger` | The rules, as pure functions | nothing |
| `src/ui` | Buttons, sheets, toasts and theme | nothing |
| `src/data` | The client, sample books and hooks | `ledger` |
| `src/features` | Queue, ledger, bills, command palette, shell | all of the above |
| `src/app` | Routes | features |

ESLint enforces the table and refuses `any`.

A decision shows at once: the screen is the confirmed books with every unconfirmed command applied on top. When one
fails it leaves the pile, so there is nothing to roll back, and trying again reuses the same key and cannot post twice.

## Connecting a real API

Implement `LedgerClient` in `src/data/client.ts` (`load` and `execute`) and hand it to `LedgerProvider`. The server must
apply the same rules itself; the ones here only make the answer instant. Two things to change for real volumes:

- `load` returns the whole books. Split it into pages per screen.
- `src/data/clock.ts` and `src/data/sample-session.tsx` stand in for the time and sign-in.

## Checks

```bash
npm run typecheck
npm run lint
npm test          # rules, including random sequences of decisions
npm run build && npm run e2e
```
