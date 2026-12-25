import type { AccountCode } from "./accounts";
import type { BankLine } from "./bank";
import { type Bill, type Books, amountDue, findById, vendorName } from "./books";
import { type IsoDate, dateOf, isPeriodOpen } from "./calendar";
import type { Applied, Context } from "./commands";
import { type JournalEntry, post } from "./journal";
import { checkOwnersLimit } from "./limits";
import { type Cents, MOST, ZERO, add, formatMoney, subtract, sumBy } from "./money";
import { plainLine } from "./names";
import { reservedIn, whyReserved } from "./payment-runs";
import { type Result, fail, ok } from "./result";
import { type Charge, creditLines, settledCharge } from "./splitting";

/** Part of a credit that pays part of a bill. Both are in Accounts Payable, so nothing is posted. */
export interface CreditUse {
  readonly id: string;
  readonly on: IsoDate;
  readonly billId: string;
  readonly amount: Cents;
}

/** Money the vendor sent instead. */
export interface CreditRefund {
  readonly id: string;
  /** The day it was posted to. */
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly lineId: string;
  readonly entryId: string;
}

/** What a vendor owes this company, because goods went back or a bill was too high. */
export interface VendorCredit extends Charge {
  readonly id: string;
  readonly vendorId: string;
  readonly number: string;
  /** The day on the paper. */
  readonly on: IsoDate;
  readonly reason: string;
  readonly voided: boolean;
  readonly entryId: string;
  /** Missing for one that was typed in. */
  readonly proposalId?: string;
  readonly uses: readonly CreditUse[];
  readonly refunds: readonly CreditRefund[];
  readonly revision: number;
}

interface OnCredit {
  readonly creditId: string;
  readonly revision: number;
}

export type VendorCreditCommand =
  | {
      readonly type: "record_vendor_credit"; readonly creditId: string; readonly vendorId: string; readonly number: string; readonly on: IsoDate; readonly amount: Cents;
      readonly account: AccountCode; readonly reason: string;
    }
  | (OnCredit & { readonly type: "use_vendor_credit"; readonly billId: string; readonly amount: Cents })
  | (OnCredit & { readonly type: "take_back_credit_use"; readonly useId: string });

export interface VendorCreditOutcome {
  readonly kind: "vendor_credit";
  readonly did: VendorCreditCommand["type"];
  readonly credit: VendorCredit;
  readonly bill?: Bill;
  readonly entry?: JournalEntry;
}

/** What can still be used, or paid out. */
export const creditLeft = ({ voided, amount, uses, refunds }: VendorCredit): Cents =>
  voided ? ZERO : subtract(amount, add(sumBy(uses, (use) => use.amount), sumBy(refunds, (refund) => refund.amount)));

export const openCredits = (books: Pick<Books, "vendorCredits">, vendorId?: string): readonly VendorCredit[] =>
  books.vendorCredits.filter((credit) => creditLeft(credit) > 0 && (vendorId === undefined || credit.vendorId === vendorId));

export const usesOn = (books: Pick<Books, "vendorCredits">, billId: string): readonly { readonly credit: VendorCredit; readonly use: CreditUse }[] =>
  books.vendorCredits.flatMap((credit) => credit.uses.filter((use) => use.billId === billId).map((use) => ({ credit, use })));

const LONGEST_NUMBER = 60;
const LONGEST_REASON = 200;
/** Those that come from the queue are named after their proposal, so a typed one can never take their place. */
const ID = /^vc-[A-Za-z0-9-]{1,60}$/;

const replace = <T extends { readonly id: string }>(items: readonly T[], next: T): readonly T[] => items.map((item) => (item.id === next.id ? next : item));
export const saveCredit = (books: Books, credit: VendorCredit): Books => ({ ...books, vendorCredits: replace(books.vendorCredits, credit) });

/** The bill with another part of it covered by credits. */
function covered(bill: Bill, by: Cents): Bill {
  const { credited: before = ZERO, ...rest } = bill;
  const credited = add(before, by);
  return { ...rest, ...(credited > 0 ? { credited } : {}), revision: bill.revision + 1 };
}

export interface NewCredit extends Charge {
  readonly id: string;
  readonly vendorId: string;
  readonly number: string;
  readonly on: IsoDate;
  readonly postingDate: IsoDate;
  readonly reason: string;
  readonly proposalId?: string;
}

/** Posts a credit and records it, whoever decided it. */
export function postCredit(books: Books, { postingDate, ...credit }: NewCredit, context: Context): Result<{ books: Books; credit: VendorCredit; entry: JournalEntry }> {
  const posted = post(
    books,
    {
      postingDate, source: { type: "VENDOR_CREDIT", id: credit.id }, description: `${vendorName(books, credit.vendorId)}, credit ${credit.number}`,
      lines: creditLines(credit), actorId: context.actorId, idempotencyKey: `credit-${credit.id}`,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const recorded: VendorCredit = { ...credit, voided: false, entryId: entry.id, uses: [], refunds: [], revision: 1 };
  return ok({ books: { ...books, ...ledger, vendorCredits: [...books.vendorCredits, recorded] }, credit: recorded, entry });
}

const TYPED_WINDOW = 30 * 86_400_000;

/** What was typed in for this vendor lately, by anybody. Several small credits count as the one they add up to. */
function typedLately(books: Books, vendorId: string, now: string): Cents {
  const typed = books.vendorCredits.filter((credit) => credit.vendorId === vendorId && credit.proposalId === undefined && !credit.voided);
  const isLate = ({ entryId }: VendorCredit) => Date.parse(findById(books.journal, entryId)?.postedAt ?? "") > Date.parse(now) - TYPED_WINDOW;
  return sumBy(typed.filter(isLate), ({ amount }) => amount);
}

/** No document shows that this credit exists, so a large one is for an owner. */
function record(books: Books, command: Extract<VendorCreditCommand, { type: "record_vendor_credit" }>, context: Context): Result<Applied> {
  const { creditId: id, vendorId, on, amount, account } = command;
  if (!findById(books.vendors, vendorId)) return fail("not_found", "This vendor does not exist.");
  if (!ID.test(id) || findById(books.vendorCredits, id)) return fail("invalid_input", "This credit cannot be entered again.");
  const number = plainLine(command.number, LONGEST_NUMBER);
  if (!number) return fail("invalid_input", `Enter the credit's number, up to ${LONGEST_NUMBER} characters.`);
  const reason = plainLine(command.reason, LONGEST_REASON);
  if (!reason) return fail("invalid_input", `Say what the credit is for, in up to ${LONGEST_REASON} characters.`);
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (amount > MOST) return fail("invalid_input", "This is more than one credit can be for.");
  const charge = settledCharge(books.accounts, { amount, account }, "credit");
  if (!charge.ok) return charge;
  if (on > dateOf(context.now)) return fail("invalid_input", "A credit cannot be dated in the future.");
  const known = books.vendorCredits.find((credit) => !credit.voided && credit.vendorId === vendorId && credit.number.toLowerCase() === number.toLowerCase());
  if (known) return fail("duplicate_bill", `Credit ${known.number} is already in the books.`);
  const allowed = checkOwnersLimit(books, context.actorId, add(typedLately(books, vendorId, context.now), amount));
  if (!allowed.ok) return allowed;
  // The paper keeps its own day, also when that month is locked.
  const posted = postCredit(books, { ...charge.value, id, vendorId, number, on, postingDate: isPeriodOpen(books.periods, on) ? on : dateOf(context.now), reason }, context);
  if (!posted.ok) return posted;
  const { credit, entry } = posted.value;
  return ok({ books: posted.value.books, outcome: { kind: "vendor_credit", did: command.type, credit, entry } });
}

function findCredit(books: Books, { creditId, revision }: OnCredit): Result<VendorCredit> {
  const credit = findById(books.vendorCredits, creditId);
  if (!credit) return fail("not_found", "This credit does not exist.");
  if (credit.revision !== revision) return fail("stale", "This credit changed while you were looking. Review it again.");
  if (credit.voided) return fail("wrong_state", "This credit was taken back.");
  return ok(credit);
}

function finish(books: Books, did: VendorCreditCommand["type"], credit: VendorCredit, bill: Bill): Result<Applied> {
  return ok({ books: { ...saveCredit(books, credit), bills: replace(books.bills, bill) }, outcome: { kind: "vendor_credit", did, credit, bill } });
}

function putOn(books: Books, command: Extract<VendorCreditCommand, { type: "use_vendor_credit" }>, context: Context): Result<Applied> {
  const found = findCredit(books, command);
  if (!found.ok) return found;
  const credit = found.value;
  const { amount } = command;
  const bill = findById(books.bills, command.billId);
  if (!bill) return fail("not_found", "This bill does not exist.");
  if (bill.voided) return fail("wrong_state", "This bill was taken back.");
  if (bill.vendorId !== credit.vendorId) return fail("invalid_input", "This credit is from another vendor.");
  const reserved = reservedIn(books, bill.id);
  if (reserved) return fail("wrong_state", whyReserved(reserved));
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (amount > creditLeft(credit)) return fail("overpaid", `Only ${formatMoney(creditLeft(credit))} is left of this credit.`);
  if (amount > amountDue(bill)) return fail("overpaid", `Only ${formatMoney(amountDue(bill))} is still owed.`);
  const used: CreditUse = { id: `use-${credit.id}-${credit.revision}`, on: dateOf(context.now), billId: bill.id, amount };
  return finish(books, command.type, { ...credit, uses: [...credit.uses, used], revision: credit.revision + 1 }, covered(bill, amount));
}

function takeBackUse(books: Books, command: Extract<VendorCreditCommand, { type: "take_back_credit_use" }>): Result<Applied> {
  const found = findCredit(books, command);
  if (!found.ok) return found;
  const credit = found.value;
  const used = findById(credit.uses, command.useId);
  const bill = used && findById(books.bills, used.billId);
  if (!used || !bill) return fail("not_found", "This credit is not used there.");
  return finish(books, command.type, { ...credit, uses: credit.uses.filter(({ id }) => id !== used.id), revision: credit.revision + 1 }, covered(bill, subtract(ZERO, used.amount)));
}

/** Why a credit has to stay in the books, or the credit. */
export function removableCredit(books: Books, creditId: string): Result<VendorCredit> {
  const credit = findById(books.vendorCredits, creditId);
  if (!credit) return fail("not_found", "The credit behind this entry is missing.");
  if (credit.uses.length > 0) return fail("not_reversible", "This credit is used on a bill. Take that back first.");
  if (credit.refunds.length > 0) return fail("not_reversible", "The vendor paid this credit out. Undo that match under Bank first.");
  return ok(credit);
}

/** Notes that a line of the bank paid this much of a credit out. */
export function refund(books: Books, creditId: string, amount: Cents, { id: lineId, revision }: BankLine, entry: JournalEntry): Books {
  const credit = findById(books.vendorCredits, creditId);
  if (!credit) return books;
  const paid: CreditRefund = { id: `${credit.id}-${lineId}-r${revision}`, on: entry.postingDate, amount, lineId, entryId: entry.id };
  return saveCredit(books, { ...credit, refunds: [...credit.refunds, paid], revision: credit.revision + 1 });
}

/** As if the line had paid none out. */
export const withoutRefunds = (books: Books, lineId: string): Books => ({
  ...books,
  vendorCredits: books.vendorCredits.map((credit) => {
    const refunds = credit.refunds.filter((paid) => paid.lineId !== lineId);
    return refunds.length === credit.refunds.length ? credit : { ...credit, refunds, revision: credit.revision + 1 };
  }),
});

export function applyVendorCreditCommand(books: Books, command: VendorCreditCommand, context: Context): Result<Applied> {
  switch (command.type) {
    case "record_vendor_credit":
      return record(books, command, context);
    case "use_vendor_credit":
      return putOn(books, command, context);
    case "take_back_credit_use":
      return takeBackUse(books, command);
  }
}
