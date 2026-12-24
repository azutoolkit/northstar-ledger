import { type BankLine, type BankMatch, type ClearingItem, itemLabel, netOf, sideOf, sizeOf, waitingItems } from "./bank";
import { type Books, customerName } from "./books";
import { type Invoice, invoiceDue } from "./invoices";
import { type Cents, cents, formatMoney, subtract, sumBy } from "./money";
import { newestFirst, placeOfLine } from "./order";

export interface Suggestion {
  readonly match: BankMatch;
  readonly reason: string;
  /** One possible answer and nothing left over: safe to post without a person. */
  readonly isExact: boolean;
}

/** The most a deposit may fall short and still be called a fee. Beyond it, something else is wrong. */
export const MAX_FEE_PERCENT = 10;

export const isPlausibleFee = (fee: Cents, gross: Cents): boolean => fee >= 0 && fee * 100 <= gross * MAX_FEE_PERCENT;

const plain = (text: string): string => text.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

/** Banks shorten and shout names, so the first word is what can be relied on. */
const mentions = (line: BankLine, name: string): boolean => {
  const first = plain(name).split(" ")[0];
  return first !== undefined && first !== "" && plain(line.description).split(" ").includes(first);
};

const clearing = (items: readonly ClearingItem[], reason: string, isExact: boolean, acceptFee = false): Suggestion => ({
  match: { kind: "clearing", itemIds: items.map((item) => item.id), acceptFee }, reason, isExact,
});

const listed = (words: readonly string[]): string => new Intl.ListFormat("en-US").format(words);

function fromClearing(books: Books, line: BankLine): Suggestion | null {
  const size = sizeOf(line);
  const items = waitingItems(books).filter((item) => item.side === sideOf(line));
  const same = items.filter((item) => netOf(item) === size);
  const named = items.filter((item) => mentions(line, item.name));
  const [only] = same;
  if (only && same.length === 1) {
    return clearing(same, `The exact amount ${only.side === "in" ? "expected from" : "sent to"} ${itemLabel(only)}`, true);
  }
  const sameNamed = same.find((item) => named.includes(item));
  if (sameNamed) return clearing([sameNamed], `One of ${same.length} payments of this amount`, false);
  if (named.length > 1 && sumBy(named, netOf) === size) return clearing(named, `Adds up to ${named.length} payments`, false);
  const short = named.find((item) => {
    const fee = subtract(netOf(item), size);
    return item.side === "in" && fee > 0 && isPlausibleFee(subtract(item.amount, size), item.amount);
  });
  return short ? clearing([short], `${short.detail}, less a fee of ${formatMoney(subtract(short.amount, size))}`, false, true) : null;
}

const numberIn = (line: BankLine, invoice: Invoice): boolean => plain(line.description).split(" ").includes(String(invoice.number));

function fromInvoices(books: Books, line: BankLine): Suggestion | null {
  if (sideOf(line) === "out") return null;
  const size = sizeOf(line);
  const open = books.invoices
    .filter((invoice) => invoiceDue(invoice) > 0 && invoice.issueDate <= line.on)
    .toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
  const numbered = open.filter((invoice) => numberIn(line, invoice));
  const named = open.filter((invoice) => mentions(line, customerName(books, invoice.customerId)));
  const sameAmount = named.find((invoice) => invoiceDue(invoice) === size);
  const candidates = numbered.length > 0 ? numbered : sameAmount ? [sameAmount] : named;
  const owed = sumBy(candidates, invoiceDue);
  if (candidates.length === 0 || size > owed) return null;

  // Oldest first. What is left over stays owed.
  let left: number = size;
  const allocations = candidates.flatMap((invoice) => {
    const amount = cents(Math.min(left, invoiceDue(invoice)));
    left -= amount;
    return amount > 0 ? [{ invoiceId: invoice.id, amount }] : [];
  });
  const paid = candidates.filter((invoice) => allocations.some((allocation) => allocation.invoiceId === invoice.id));
  const label = `${paid.length === 1 ? "invoice" : "invoices"} ${listed(paid.map((invoice) => String(invoice.number)))}`;
  const missing = subtract(sumBy(paid, invoiceDue), size);
  return {
    match: { kind: "invoices", allocations },
    reason: missing > 0 ? `Pays ${label}, ${formatMoney(missing)} short` : `Pays ${label} in full`,
    isExact: false,
  };
}

/** The newest line with the same words, going the same way, that went straight to an account. */
export function lastLike(books: Pick<Books, "bankLines">, line: BankLine): BankLine | undefined {
  const words = plain(line.description);
  const like = books.bankLines.filter((other) => other.match?.how.kind === "account" && sideOf(other) === sideOf(line) && plain(other.description) === words);
  return newestFirst(like, placeOfLine)[0];
}

function fromHabit(books: Books, line: BankLine): Suggestion | null {
  const before = lastLike(books, line);
  return before?.match?.how.kind === "account" ? { match: before.match.how, reason: "The same as last time", isExact: false } : null;
}

/** What a bank line most likely is, from what the books already know. Nothing here changes them. */
export const suggestMatch = (books: Books, line: BankLine): Suggestion | null =>
  fromClearing(books, line) ?? fromInvoices(books, line) ?? fromHabit(books, line);
