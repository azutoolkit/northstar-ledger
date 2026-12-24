import { type AccountCode, isDebitNormal } from "./accounts";
import { type IsoDate, type Period, isPeriodOpen } from "./calendar";
import { type Cents, ZERO, subtract, sumBy } from "./money";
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
  | "REVERSAL";

export interface EntryDraft {
  readonly postingDate: IsoDate;
  readonly source: { readonly type: SourceType; readonly id: string };
  readonly description: string;
  readonly lines: readonly JournalLine[];
  readonly actorId: string;
  /** The same key never posts twice: a repeat answers with the entry already there. */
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

export interface Posting {
  readonly journal: readonly JournalEntry[];
  readonly entry: JournalEntry;
}

export function post(
  journal: readonly JournalEntry[],
  periods: readonly Period[],
  draft: EntryDraft,
  postedAt: string,
): Result<Posting> {
  const existing = journal.find((entry) => entry.idempotencyKey === draft.idempotencyKey);
  if (existing) return ok({ journal, entry: existing });

  const checked = checkLines(draft.lines);
  if (!checked.ok) return checked;
  if (!isPeriodOpen(periods, draft.postingDate)) {
    return fail("period_closed", `${draft.postingDate} is in a closed period. Choose a date in an open one.`);
  }

  const number = (journal.at(-1)?.number ?? 0) + 1;
  const entry: JournalEntry = { ...draft, id: `je-${number}`, number, postedAt };
  return ok({ journal: [...journal, entry], entry });
}

export const reversedLines = (lines: readonly JournalLine[]): readonly JournalLine[] =>
  lines.map((line) => ({ account: line.account, debit: line.credit, credit: line.debit }));

export const findReversal = (journal: readonly JournalEntry[], entryId: string): JournalEntry | undefined =>
  journal.find((entry) => entry.reversesId === entryId);

/** Every entry a document has posted, oldest first. */
export const entriesOf = (journal: readonly JournalEntry[], sourceId: string): readonly JournalEntry[] =>
  journal.filter((entry) => entry.source.id === sourceId);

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

/** The balance of an account on its normal side: what an accountant expects to be positive. */
export function balanceOf(journal: readonly JournalEntry[], account: AccountCode): Cents {
  const lines = journal.flatMap((entry) => entry.lines).filter((line) => line.account === account);
  const [plus, minus] = isDebitNormal(account)
    ? [totalDebit(lines), totalCredit(lines)]
    : [totalCredit(lines), totalDebit(lines)];
  return subtract(plus, minus);
}
