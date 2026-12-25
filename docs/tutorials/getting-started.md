---
description: "Run Northstar Ledger on your machine, first in the browser alone and then with its server."
---

# Getting started

## In the browser alone

You need Node.js 22 or newer.

```bash
git clone https://github.com/azutoolkit/northstar-ledger
cd northstar-ledger
npm install
npm run dev
```

Open <http://localhost:3000>. You are in the books of a made-up coffee company, and the browser keeps them. The clock is
fixed at December 24, 2026, so the sample always reads the same.

Try this first:

1. Open a stopped bill in the **Queue** and read why it stopped.
2. Open the bill of Tidewater Packaging under **Needs your decision** and approve it with `A`.
3. Take that back with `Z` while the note about it is still on the screen. The **Ledger** now has the entry and a second
   one that reverses it, because nothing is ever removed.
4. Open **Bank** and match a line with `M`.

The name at the bottom left opens the sample settings: act as another person (large bills need two), change the theme,
simulate an outage, or start over.

## With the server

The server keeps the books in PostgreSQL. Only with it can bills and contracts be added as files, invoices be sent, and
Square, PayPal, a bank or accounting software be connected. It needs Crystal 1.22.1 or newer, PostgreSQL and Redis 6.2 or newer.
Reading files also needs an API key for Claude.

```bash
cd server
shards install
cp .env.development.example .env   # then set DATABASE_URL to an empty database, and NORTHSTAR_SECRET
shards build
bin/northstar migrate
bin/northstar serve                # http://127.0.0.1:4000
```

In a second terminal, start the worker. It reads files and does what follows from changes:

```bash
cd server
bin/northstar work
```

In a third, start the interface against the server:

```bash
NORTHSTAR_API_URL=http://127.0.0.1:4000 npm run dev
```

Open <http://localhost:3000> and choose **Try the sample company**. The server makes a copy that only your browser can open.

For real books, follow [In production](https://github.com/azutoolkit/northstar-ledger/blob/main/server/README.md#in-production).

## See also

- [Bills](../reference/bills.md)
- [Keys](../reference/keys.md)
- [How it is built](../explanation/how-it-is-built.md)
