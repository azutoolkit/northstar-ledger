import { type AccountCode, isDebitNormal } from "./accounts";
import { type IsoDate, type Period, isPeriodOpen } from "./calendar";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";
import { type Result, fail, ok } from "./result";

export interface JournalLine {
  readonly account: AccountCode;
  readonly debit: Cents;
  readonly credit: Cents;
}

export type SourceType =
  | "OPENING"
  | "INVOICE"
  | "CUSTOMER_PAYMENT"
  | "SETTLEMENT"
  | "CREDIT_NOTE"
  | "WRITE_OFF"
  | "CARD_SALES"
  | "BANK"
  | "BILL"
  | "BILL_PAYMENT"
  /** What a vendor owes back. */
  | "VENDOR_CREDIT"
  /** A deposit that pays an invoice. */
  | "DEPOSIT"
  /** Money that moved between the bank and Plaid. */
  | "SWEEP"
  /** Money that moved at a service, once somebody has said what it was. */
  | "MOVEMENT"
  | "REVERSAL";

export interface EntryDraft {
  readonly postingDate: IsoDate;
  readonly source: { readonly type: SourceType; readonly id: string };
  readonly description: string;
  readonly lines: readonly JournalLine[];
  readonly actorId: string;
  /** The same key never posts twice: a repeat answers with the entry already there, and anything else is refused. */
  readonly idempotencyKey: string;
  readonly reversesId?: string;
}

/** A posted entry. Nothing in this module changes one: a correction is another entry. */
export interface JournalEntry extends EntryDraft {
  readonly id: string;
  readonly number: number;
  readonly postedAt: string;
}

export const debit = (account: AccountCode, amount: Cents): JournalLine => ({ account, debit: amount, credit: ZERO });
export const credit = (account: AccountCode, amount: Cents): JournalLine => ({ account, debit: ZERO, credit: amount });

export const totalDebit = (lines: readonly JournalLine[]): Cents => sumBy(lines, (line) => line.debit);
export const totalCredit = (lines: readonly JournalLine[]): Cents => sumBy(lines, (line) => line.credit);

const isOneSided = ({ debit: dr, credit: cr }: JournalLine): boolean => (dr > 0 && cr === 0) || (cr > 0 && dr === 0);

export function checkLines(lines: readonly JournalLine[]): Result<Cents> {
  if (lines.length < 2) return fail("invalid_line", "An entry needs at least two lines.");
  if (!lines.every(isOneSided)) return fail("invalid_line", "Each line is either a debit or a credit, above zero.");
  const total = totalDebit(lines);
  if (total !== totalCredit(lines)) return fail("unbalanced", "Debits and credits must be equal.");
  return ok(total);
}

/**
 * What posting reads and changes. The totals are kept along the way, so nobody needs the whole journal to know a balance
 * or the next number.
 */
export interface Ledger {
  readonly journal: readonly JournalEntry[];
  readonly periods: readonly Period[];
  /** Debits less credits, for every account that was ever used. */
  readonly balances: Readonly<Partial<Record<AccountCode, Cents>>>;
  /** The number of the entry posted last. */
  readonly lastEntry: number;
}

export interface Posting {
  readonly ledger: Omit<Ledger, "periods">;
  readonly entry: JournalEntry;
}

/** Whether a repeat asks for what is there. Who asks makes no difference. */
const isSameEntry = (one: EntryDraft, other: EntryDraft): boolean =>
  one.postingDate === other.postingDate && one.source.type === other.source.type && one.source.id === other.source.id &&
  one.description === other.description && one.reversesId === other.reversesId && one.lines.length === other.lines.length &&
  one.lines.every((line, index) => {
    const its = other.lines[index];
    return its?.account === line.account && its.debit === line.debit && its.credit === line.credit;
  });

export function post(
  { journal, periods, balances, lastEntry }: Ledger,
  draft: EntryDraft,
  postedAt: string,
): Result<Posting> {
  const existing = journal.find((entry) => entry.idempotencyKey === draft.idempotencyKey);
  if (existing && !isSameEntry(existing, draft)) return fail("already_posted", "Something else was already posted in its place.");
  if (existing) return ok({ ledger: { journal, balances, lastEntry }, entry: existing });

  const checked = checkLines(draft.lines);
  if (!checked.ok) return checked;
  if (!isPeriodOpen(periods, draft.postingDate)) {
    return fail("period_closed", `${draft.postingDate} is in a closed period. Choose a date in an open one.`);
  }

  const number = lastEntry + 1;
  const entry: JournalEntry = { ...draft, id: `je-${number}`, number, postedAt };
  const next = { ...balances };
  for (const line of entry.lines) next[line.account] = add(next[line.account] ?? ZERO, subtract(line.debit, line.credit));
  return ok({ ledger: { journal: [...journal, entry], balances: next, lastEntry: number }, entry });
}

export const reversedLines = (lines: readonly JournalLine[]): readonly JournalLine[] =>
  lines.map((line) => ({ account: line.account, debit: line.credit, credit: line.debit }));

export const findReversal = (journal: readonly JournalEntry[], entryId: string): JournalEntry | undefined =>
  journal.find((entry) => entry.reversesId === entryId);

/** Opening balances, and what took them back. */
export function openingIds(journal: readonly JournalEntry[]): ReadonlySet<string> {
  const posted = new Set(journal.filter(({ source }) => source.type === "OPENING").map(({ id }) => id));
  return new Set([...posted, ...journal.filter(({ reversesId }) => reversesId !== undefined && posted.has(reversesId)).map(({ id }) => id)]);
}

/** Every entry a document has posted, oldest first. An old one came in with the opening balances. */
export const entriesOf = (journal: readonly JournalEntry[], document: { readonly id: string; readonly entryId?: string }): readonly JournalEntry[] =>
  journal.filter((entry) => entry.source.id === document.id || entry.id === document.entryId);

/** What several entries come to together. An account that ends where it began is left out. */
export function combinedLines(entries: readonly Pick<JournalEntry, "lines">[]): readonly JournalLine[] {
  const lines = entries.flatMap((entry) => entry.lines);
  return [...new Set(lines.map((line) => line.account))].flatMap((account) => {
    const own = lines.filter((line) => line.account === account);
    const net = subtract(totalDebit(own), totalCredit(own));
    if (net === 0) return [];
    return [net > 0 ? debit(account, net) : credit(account, subtract(ZERO, net))];
  }).sort((a, b) => Number(b.debit > 0) - Number(a.debit > 0));
}

const onNormalSide = (account: AccountCode, debitsLessCredits: Cents): Cents =>
  isDebitNormal(account) ? debitsLessCredits : subtract(ZERO, debitsLessCredits);

/** The balance of an account on its normal side: what an accountant expects to be positive. */
export const balanceOf = ({ balances }: Pick<Ledger, "balances">, account: AccountCode): Cents => onNormalSide(account, balances[account] ?? ZERO);

/** What one entry does to an account, on the same side as its balance. */
export function effectOn(account: AccountCode, entry: Pick<JournalEntry, "lines">): Cents {
  const lines = entry.lines.filter((line) => line.account === account);
  return onNormalSide(account, subtract(totalDebit(lines), totalCredit(lines)));
}
