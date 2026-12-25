import type { AccountCode } from "./accounts";
import type { Books } from "./books";
import { type IsoDate, daysBetween } from "./calendar";
import { quoted } from "./csv";
import { invoiceTotal } from "./invoices";
import { ZERO, type Cents, add, subtract, sumBy } from "./money";

export type AgingSide = "receivables" | "payables";

/** What was left of an invoice, a bill or a vendor's credit on a day. A credit takes from what is owed, so it is below zero. */
export interface AgedDocument {
  readonly kind: "invoice" | "bill" | "credit";
  readonly id: string;
  /** The customer or the vendor. */
  readonly partyId: string;
  readonly number: string;
  readonly on: IsoDate;
  /** A credit has none, so it has the day it is dated. */
  readonly dueDate: IsoDate;
  readonly left: Cents;
}

export interface Aging {
  readonly side: AgingSide;
  readonly on: IsoDate;
  /** What the account holds on that day, as the journal has it. */
  readonly balance: Cents;
  readonly documents: readonly AgedDocument[];
}

export const AGED_ACCOUNT: Readonly<Record<AgingSide, AccountCode>> = { receivables: "1020", payables: "2010" };

type Document = Omit<AgedDocument, "left">;

const documentsOf = (books: Books, side: AgingSide): readonly Document[] =>
  side === "receivables"
    ? books.invoices.map(({ id, customerId, number, reference, issueDate, dueDate }) => ({ kind: "invoice", id, partyId: customerId, number: reference ?? String(number ?? ""), on: issueDate, dueDate }))
    : [
        ...books.bills.map(({ id, vendorId, number, billDate, dueDate }) => ({ kind: "bill" as const, id, partyId: vendorId, number, on: billDate, dueDate })),
        ...books.vendorCredits.map(({ id, vendorId, number, on }) => ({ kind: "credit" as const, id, partyId: vendorId, number, on, dueDate: on })),
      ];

/**
 * Who owed what on a day. Nearly every entry in these accounts names its document, so this is the journal, sorted by
 * document. The few that do not are put to theirs by hand: opening balances, uses of a credit, which post nothing, and
 * what a bank line brought back or paid out. The server does the same in `books/aging.cr`.
 */
export function agingOf(books: Books, side: AgingSide, on: IsoDate): Aging {
  const account = AGED_ACCOUNT[side];
  const left = new Map<string, Cents>();
  const put = (id: string, amount: Cents) => left.set(id, add(left.get(id) ?? ZERO, amount));
  const reversed = new Set(books.journal.map(({ reversesId }) => reversesId));
  let balance = ZERO;
  const standing = new Set<string>();
  for (const { id, postingDate, source, lines } of books.journal) {
    if (postingDate > on) continue;
    const net = sumBy(lines.filter((line) => line.account === account), ({ debit, credit }) => (side === "receivables" ? subtract(debit, credit) : subtract(credit, debit)));
    if (net === 0) continue;
    balance = add(balance, net);
    put(source.id, net);
    if (!reversed.has(id)) standing.add(id);
  }
  const opened = side === "receivables" ? books.invoices.map((invoice) => ({ id: invoice.id, entryId: invoice.entryId, total: invoiceTotal(invoice) })) : books.bills.map(({ id, entryId, amount }) => ({ id, entryId, total: amount }));
  const openings = new Set(books.journal.filter(({ id, source }) => source.type === "OPENING" && standing.has(id)).map(({ id }) => id));
  for (const { id, entryId, total } of opened) if (entryId && openings.has(entryId)) put(id, total);
  if (side === "payables") {
    for (const { id, uses, refunds } of books.vendorCredits) {
      for (const { billId, amount } of uses.filter((use) => use.on <= on)) {
        put(billId, subtract(ZERO, amount));
        put(id, amount);
      }
      for (const { amount } of refunds.filter((refund) => refund.on <= on)) put(id, amount);
    }
    const lines = new Set(books.journal.filter(({ id, source }) => source.type === "SETTLEMENT" && standing.has(id)).map(({ source }) => source.id));
    for (const { billId, returnedLineId, amount } of books.billPayments) if (returnedLineId && lines.has(returnedLineId)) put(billId, amount);
  }
  const documents = documentsOf(books, side)
    .flatMap((document) => {
      const amount = left.get(document.id) ?? ZERO;
      return amount === 0 ? [] : [{ ...document, left: amount }];
    })
    .toSorted((a, b) => (a.dueDate === b.dueDate ? (a.id < b.id ? -1 : 1) : a.dueDate < b.dueDate ? -1 : 1));
  return { side, on, balance, documents };
}

// --- The report

export const BUCKETS = ["Not due", "1–30", "31–60", "61–90", "Over 90"] as const;

/** Which column a document is in: a credit in none of them. */
export function bucketOf({ kind, dueDate }: AgedDocument, on: IsoDate): number | null {
  if (kind === "credit") return null;
  return Math.min(4, Math.max(0, Math.ceil(daysBetween(dueDate, on) / 30)));
}

export interface AgedAmounts {
  /** One for each of `BUCKETS`. */
  readonly buckets: readonly Cents[];
  readonly credits: Cents;
  readonly total: Cents;
}

export interface AgedParty extends AgedAmounts {
  readonly id: string;
  readonly name: string;
  readonly documents: readonly AgedDocument[];
}

export function amountsOf(documents: readonly AgedDocument[], on: IsoDate): AgedAmounts {
  const inBucket = (bucket: number | null): Cents => sumBy(documents.filter((document) => bucketOf(document, on) === bucket), ({ left }) => left);
  return { buckets: BUCKETS.map((_, index) => inBucket(index)), credits: inBucket(null), total: sumBy(documents, ({ left }) => left) };
}

/** By name, each with what it is made of. */
export function partiesOf({ documents, on }: Aging, parties: readonly { readonly id: string; readonly name: string }[]): readonly AgedParty[] {
  return parties
    .flatMap(({ id, name }) => {
      const own = documents.filter(({ partyId }) => partyId === id);
      return own.length === 0 ? [] : [{ id, name, documents: own, ...amountsOf(own, on) }];
    })
    .toSorted((a, b) => a.name.localeCompare(b.name));
}

/** What the account holds and no document explains: only a match in the bank that was undone on a later day. */
export const unexplained = ({ balance, documents }: Aging): Cents => subtract(balance, sumBy(documents, ({ left }) => left));

const amountText = (amount: Cents): string => (amount / 100).toFixed(2);

/** One line for each document. */
export function agingCsv(aging: Aging, parties: readonly AgedParty[]): string {
  const head = [aging.side === "receivables" ? "Customer" : "Vendor", "Type", "Number", "Date", "Due", "Days late", "Column", "Left"];
  const rows = parties.flatMap(({ name, documents }) =>
    documents.map((document) => {
      const { kind, number, on, dueDate, left } = document;
      const bucket = bucketOf(document, aging.on);
      const isCredit = bucket === null;
      return [name, { invoice: "Invoice", bill: "Bill", credit: "Credit" }[kind], number, on, isCredit ? "" : dueDate, isCredit ? "" : String(Math.max(0, daysBetween(dueDate, aging.on))), isCredit ? "Unused credits" : (BUCKETS[bucket] ?? ""), amountText(left)];
    }),
  );
  const rest = unexplained(aging);
  const end = [...(rest === 0 ? [] : [["Undone since", "", "", "", "", "", "", amountText(rest)]]), ["Total", "", "", "", "", "", "", amountText(aging.balance)]];
  // An amount below zero is no formula, so amounts are left as they are.
  const line = (cells: readonly string[]): string => `${[...cells.slice(0, -1).map(quoted), `"${cells.at(-1) ?? ""}"`].join(",")}\r\n`;
  return [head, ...rows, ...end].map(line).join("");
}
