import { type AgedDocument, BUCKETS, agingOf, bucketOf } from "./aging";
import type { Books } from "./books";
import { type IsoDate, daysBetween } from "./calendar";
import { amountText, quoted } from "./csv";
import { invoiceNumber, invoiceTotal } from "./invoices";
import type { JournalEntry, SourceType } from "./journal";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";

/** What happened to one invoice on a day, as it changed what the customer owes. */
export interface StatementLine {
  readonly on: IsoDate;
  /** What it was, or with `undone` what was taken back. */
  readonly kind: SourceType;
  readonly undone?: true;
  readonly invoiceId: string;
  readonly number: string;
  readonly dueDate: IsoDate;
  /** Below zero for what the customer owes less. */
  readonly amount: Cents;
}

/** A customer's account from one day to another. */
export interface CustomerStatement {
  readonly customerId: string;
  readonly from: IsoDate;
  readonly to: IsoDate;
  /** Owed before the first day. */
  readonly before: Cents;
  readonly lines: readonly StatementLine[];
  /** Owed at the end of the last day, the same as in the aging report of that day. */
  readonly after: Cents;
  /** What was left of each invoice at the end of the last day. */
  readonly documents: readonly AgedDocument[];
  /** Paid ahead and not used at the end of the last day. It is not taken off what is owed. */
  readonly deposits: Cents;
}

/** Days in the longest statement. */
const LONGEST = 366;

/** Why there is no statement of these days, if there is none. */
export function spanProblem(from: IsoDate, to: IsoDate, today: IsoDate): string | undefined {
  if (from > to) return "The first day is after the last.";
  if (from > today) return "These days are still to come.";
  return daysBetween(from, to) >= LONGEST ? "A statement is for a year at most." : undefined;
}

/**
 * The journal of what customers owe, for one of them. Something that was taken back in the same days is left out along
 * with what took it back: it is no news to the customer. The server does the same in `books/customer_statement.cr`.
 */
export function statementOf(books: Books, customerId: string, from: IsoDate, last: IsoDate, today: IsoDate): CustomerStatement {
  const to = last < today ? last : today;
  const invoices = new Map(books.invoices.filter((invoice) => invoice.customerId === customerId).map((invoice) => [invoice.id, invoice]));
  const entries = new Map(books.journal.map((entry) => [entry.id, entry]));
  const reversedOn = new Map(books.journal.flatMap(({ reversesId, postingDate }) => (reversesId ? [[reversesId, postingDate] as const] : [])));
  const lineOf = (entry: Pick<JournalEntry, "postingDate" | "source" | "reversesId">, invoiceId: string, amount: Cents): readonly StatementLine[] => {
    const invoice = invoices.get(invoiceId);
    if (!invoice || amount === 0 || entry.postingDate > to) return [];
    const undoes = entry.reversesId === undefined ? undefined : entries.get(entry.reversesId);
    return [{ on: entry.postingDate, kind: (undoes ?? entry).source.type, ...(undoes ? { undone: true } : {}), invoiceId, number: invoiceNumber(invoice), dueDate: invoice.dueDate, amount }];
  };
  const isUndoneWithin = ({ id, reversesId, postingDate }: JournalEntry): boolean => {
    const made = reversesId === undefined ? postingDate : (entries.get(reversesId)?.postingDate ?? "");
    const undone = reversesId === undefined ? reversedOn.get(id) : postingDate;
    return undone !== undefined && made >= from && made <= to && undone >= from && undone <= to;
  };
  const lines = books.journal.flatMap((entry) => {
    if (entry.source.type === "OPENING") {
      return reversedOn.has(entry.id) ? [] : books.invoices.filter(({ entryId }) => entryId === entry.id).flatMap((invoice) => lineOf(entry, invoice.id, invoiceTotal(invoice)));
    }
    if (isUndoneWithin(entry)) return [];
    return lineOf(entry, entry.source.id, sumBy(entry.lines.filter(({ account }) => account === "1020"), ({ debit, credit }) => subtract(debit, credit)));
  }).toSorted((a, b) => (a.on === b.on ? 0 : a.on < b.on ? -1 : 1));
  const amountOf = ({ amount }: StatementLine): Cents => amount;
  return {
    customerId, from, to,
    before: sumBy(lines.filter(({ on }) => on < from), amountOf),
    lines: lines.filter(({ on }) => on >= from),
    after: sumBy(lines, amountOf),
    documents: agingOf(books, "receivables", to).documents.filter(({ partyId }) => partyId === customerId),
    deposits: heldFor(books, customerId, to, entries, reversedOn),
  };
}

function heldFor(books: Books, customerId: string, to: IsoDate, entries: ReadonlyMap<string, JournalEntry>, reversedOn: ReadonlyMap<string, IsoDate>): Cents {
  const stood = (entryId: string): boolean => (entries.get(entryId)?.postingDate ?? "9999") <= to && (reversedOn.get(entryId) ?? "9999") > to;
  const own = books.deposits.filter((deposit) => deposit.customerId === customerId && stood(deposit.entryId));
  return sumBy(own, ({ amount, uses, refunds }) => subtract(amount, sumBy([...uses, ...refunds].filter(({ entryId }) => stood(entryId)), (gone) => gone.amount)));
}

const KINDS: Partial<Record<SourceType, readonly [did: string, undone: string]>> = {
  OPENING: ["Invoice", "Invoice"],
  INVOICE: ["Invoice", "Invoice taken back"],
  CUSTOMER_PAYMENT: ["Payment", "Payment taken back"],
  CREDIT_NOTE: ["Credit", "Credit taken back"],
  WRITE_OFF: ["Written off", "Expected again"],
  DEPOSIT: ["Deposit used", "Deposit given back"],
};

/** "Payment, invoice 1008" */
export function lineLabel({ kind, undone, number }: Pick<StatementLine, "kind" | "undone" | "number">): string {
  const [did, taken] = KINDS[kind] ?? ["Correction", "Correction"];
  const what = undone ? taken : did;
  return what === "Invoice" ? `Invoice ${number}` : `${what}, invoice ${number}`;
}

/** What was owed after each line. */
export function runningBalances({ before, lines }: Pick<CustomerStatement, "before" | "lines">): readonly Cents[] {
  let balance = before;
  return lines.map(({ amount }) => (balance = add(balance, amount)));
}

/** How much of what is left is how late, the parts that are nothing left out. */
export function lateness({ documents, to }: Pick<CustomerStatement, "documents" | "to">): readonly { readonly name: string; readonly amount: Cents }[] {
  return BUCKETS.map((name, index) => ({ name: index === 0 ? "Not due yet" : `${name} days late`, amount: sumBy(documents.filter((document) => bucketOf(document, to) === index), ({ left }) => left) })).filter(({ amount }) => amount !== 0);
}

export const statementFile = ({ from, to }: Pick<CustomerStatement, "from" | "to">): string => `statement-${from}-${to}`;

export function statementCsv(statement: CustomerStatement, name: string): string {
  const { from, to, before, lines, after, deposits } = statement;
  const balances = runningBalances(statement);
  const rows: readonly (readonly [string, string, string, Cents | null, Cents])[] = [
    [from, "Owed before", "", null, before],
    ...lines.map((line, index) => [line.on, lineLabel(line), line.kind === "INVOICE" || line.kind === "OPENING" ? line.dueDate : "", line.amount, balances[index] ?? ZERO] as const),
    [to, "Owed after", "", null, after],
    ...(deposits === 0 ? [] : [[to, "Deposits not used yet, not taken off", "", null, deposits] as const]),
  ];
  // An amount below zero is no formula, so amounts are left as they are.
  const text = rows.map(([on, what, due, amount, balance]) => `${[name, on, what, due].map(quoted).join(",")},"${amount === null ? "" : amountText(amount)}","${amountText(balance)}"\r\n`);
  return `${["Customer", "Date", "What", "Due", "Amount", "Balance"].map(quoted).join(",")}\r\n${text.join("")}`;
}
