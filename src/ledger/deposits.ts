import { type Books, customerName, findById } from "./books";
import { type IsoDate, dateOf } from "./calendar";
import type { Applied, Context } from "./commands";
import { paidBy, unpaid } from "./deposit-requests";
import { type Invoice, invoiceDue, invoiceNumber } from "./invoices";
import { type JournalEntry, credit, debit, post, reversedLines } from "./journal";
import { type Cents, ZERO, add, formatMoney, subtract, sumBy } from "./money";
import { type Result, fail, ok } from "./result";

/** Part of a deposit that pays part of an invoice. */
export interface DepositUse {
  readonly id: string;
  readonly on: IsoDate;
  readonly invoiceId: string;
  readonly amount: Cents;
  readonly entryId: string;
}

/** Money the customer got back, at the bank or from the service that took the deposit. */
export interface DepositRefund {
  readonly id: string;
  /** The day it was posted to. */
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly lineId?: string;
  readonly movementId?: string;
  readonly entryId: string;
}

/** Money a customer paid before there was an invoice for it. It is owed to them until it is used or paid back. */
export interface Deposit {
  readonly id: string;
  readonly customerId: string;
  /** The day it was posted to. */
  readonly on: IsoDate;
  /** The day the money came, which is an earlier one when its month was locked before anybody said what it was. */
  readonly cameOn: IsoDate;
  /** Since when the books owe what is left of it: the day it was posted to, or the last use or refund was taken back. */
  readonly owedOn: IsoDate;
  readonly amount: Cents;
  /** Where it arrived: at the bank, or at a service. */
  readonly lineId?: string;
  readonly movementId?: string;
  readonly entryId: string;
  /** What brought it was taken back. */
  readonly voided: boolean;
  readonly uses: readonly DepositUse[];
  readonly refunds: readonly DepositRefund[];
  readonly revision: number;
}

interface OnDeposit {
  readonly depositId: string;
  readonly revision: number;
}

export type DepositCommand =
  | (OnDeposit & { readonly type: "use_deposit"; readonly invoiceId: string; readonly amount: Cents })
  | (OnDeposit & { readonly type: "take_back_deposit_use"; readonly useId: string });

export interface DepositOutcome {
  readonly kind: "deposit";
  readonly did: DepositCommand["type"];
  readonly deposit: Deposit;
  readonly invoice: Invoice;
  readonly entry: JournalEntry;
}

const refunded = ({ refunds }: Deposit): Cents => sumBy(refunds, ({ amount }) => amount);

/** What can still be used, or paid back. */
export const depositLeft = (deposit: Deposit): Cents =>
  deposit.voided ? ZERO : subtract(deposit.amount, add(sumBy(deposit.uses, ({ amount }) => amount), refunded(deposit)));

export const openDeposits = (books: Pick<Books, "deposits">, customerId?: string): readonly Deposit[] =>
  books.deposits.filter((deposit) => depositLeft(deposit) > 0 && (customerId === undefined || deposit.customerId === customerId));

export const depositsOn = (books: Pick<Books, "deposits">, invoiceId: string): readonly { readonly deposit: Deposit; readonly use: DepositUse }[] =>
  books.deposits.flatMap((deposit) => deposit.uses.filter((use) => use.invoiceId === invoiceId).map((use) => ({ deposit, use })));

const replace = <T extends { readonly id: string }>(items: readonly T[], next: T): readonly T[] => items.map((item) => (item.id === next.id ? next : item));
const saveDeposit = (books: Books, deposit: Deposit): Books => ({ ...books, deposits: replace(books.deposits, { ...deposit, revision: deposit.revision + 1 }) });

type Origin = { readonly lineId: string } | { readonly movementId: string };

/** Notes that an entry brought money in that no invoice asked for, and which request it pays. */
export function keep(books: Books, customerId: string, amount: Cents, origin: Origin, cameOn: IsoDate, revision: number, entry: JournalEntry, requestId?: string): { readonly books: Books; readonly deposit: Deposit } {
  const from = "lineId" in origin ? origin.lineId : origin.movementId;
  const deposit: Deposit = { id: `deposit-${from}-r${revision}`, customerId, on: entry.postingDate, cameOn, owedOn: entry.postingDate, amount, ...origin, entryId: entry.id, voided: false, uses: [], refunds: [], revision: 1 };
  const kept = { ...books, deposits: [...books.deposits, deposit] };
  return { books: requestId === undefined ? kept : paidBy(kept, requestId, deposit.id), deposit };
}

/** Why a deposit cannot leave the books with what brought it, or the deposit. */
export function removableDeposit(deposit: Deposit): Result<Deposit> {
  if (deposit.uses.length > 0) return fail("not_reversible", "This deposit is used on an invoice. Take that back first.");
  if (deposit.refunds.length > 0) return fail("not_reversible", "Some of this deposit was paid back. Take that back first.");
  return ok(deposit);
}

export const withoutDeposit = (books: Books, deposit: Deposit): Books => unpaid(saveDeposit(books, { ...deposit, voided: true }), deposit.id);

/** Whether this much of a deposit can have been paid back with money that left on this day. */
export function refundable(books: Books, depositId: string, amount: Cents, on: IsoDate): Result<Deposit> {
  const deposit = findById(books.deposits, depositId);
  if (!deposit || deposit.voided) return fail("not_found", "One of these deposits does not exist.");
  if (on < deposit.cameOn) return fail("invalid_input", "This deposit came after this money left.");
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  const left = depositLeft(deposit);
  if (amount <= left) return ok(deposit);
  return fail("overpaid", `Only ${formatMoney(left)} is left of this deposit.${deposit.uses.length > 0 ? " Take back what was used of it first." : ""}`);
}

/** The day to post a refund to: not before the books owe the money, or 2300 would be below zero in between. */
export const refundDay = (deposits: readonly Pick<Deposit, "owedOn">[], day: IsoDate): IsoDate => deposits.reduce((latest, { owedOn }) => (owedOn > latest ? owedOn : latest), day);

/** What the limit goes by: several small ones count as the one they add up to. */
export const refundedWith = (deposit: Deposit, amount: Cents): Cents => add(refunded(deposit), amount);

export function payBack(books: Books, depositId: string, amount: Cents, origin: Origin, revision: number, entry: JournalEntry): Books {
  const deposit = findById(books.deposits, depositId);
  if (!deposit) return books;
  const from = "lineId" in origin ? origin.lineId : origin.movementId;
  const paid: DepositRefund = { id: `${deposit.id}-${from}-r${revision}`, on: entry.postingDate, amount, ...origin, entryId: entry.id };
  return saveDeposit(books, { ...deposit, refunds: [...deposit.refunds, paid] });
}

/** As if nothing had been paid back with this entry, from the day on that it was reversed. */
export function withoutPayBack(books: Books, entryId: string, on: IsoDate): Books {
  return books.deposits
    .filter(({ refunds }) => refunds.some((paid) => paid.entryId === entryId))
    .reduce((current, deposit) => saveDeposit(current, { ...deposit, owedOn: refundDay([deposit], on), refunds: deposit.refunds.filter((paid) => paid.entryId !== entryId) }), books);
}

function findDeposit(books: Books, { depositId, revision }: OnDeposit): Result<Deposit> {
  const deposit = findById(books.deposits, depositId);
  if (!deposit) return fail("not_found", "This deposit does not exist.");
  if (deposit.revision !== revision) return fail("stale", "This deposit changed while you were looking. Review it again.");
  if (deposit.voided) return fail("wrong_state", "This deposit was taken back.");
  return ok(deposit);
}

/** The invoice with another part of it covered by deposits. */
function covered(invoice: Invoice, by: Cents): Invoice {
  const { deposited: before = ZERO, ...rest } = invoice;
  const deposited = add(before, by);
  return { ...rest, ...(deposited > 0 ? { deposited } : {}), revision: invoice.revision + 1 };
}

function finish(books: Books, did: DepositCommand["type"], deposit: Deposit, invoice: Invoice, entry: JournalEntry): Result<Applied> {
  const saved = { ...saveDeposit(books, deposit), invoices: replace(books.invoices, invoice) };
  return ok({ books: saved, outcome: { kind: "deposit", did, deposit: { ...deposit, revision: deposit.revision + 1 }, invoice, entry } });
}

const labelOf = (books: Books, invoice: Invoice): string => `${customerName(books, invoice.customerId)}, invoice ${invoiceNumber(invoice)}`;

function putOn(books: Books, command: Extract<DepositCommand, { type: "use_deposit" }>, context: Context): Result<Applied> {
  const found = findDeposit(books, command);
  if (!found.ok) return found;
  const deposit = found.value;
  const { amount } = command;
  const invoice = findById(books.invoices, command.invoiceId);
  if (!invoice) return fail("not_found", "This invoice does not exist.");
  if (invoice.state !== "ISSUED") return fail("wrong_state", "This invoice is not open.");
  if (invoice.customerId !== deposit.customerId) return fail("invalid_input", "This deposit is from another customer.");
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (amount > depositLeft(deposit)) return fail("overpaid", `Only ${formatMoney(depositLeft(deposit))} is left of this deposit.`);
  if (amount > invoiceDue(invoice)) return fail("overpaid", `Only ${formatMoney(invoiceDue(invoice))} is still owed.`);
  const id = `use-${deposit.id}-${deposit.revision}`;
  const on = dateOf(context.now);
  const posted = post(
    books,
    // It is the invoice's, because that is what its customer owes less of.
    {
      postingDate: on, source: { type: "DEPOSIT", id: invoice.id }, description: `Deposit used on ${labelOf(books, invoice)}`, lines: [debit("2300", amount), credit("1020", amount)],
      actorId: context.actorId, idempotencyKey: id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const used: DepositUse = { id, on, invoiceId: invoice.id, amount, entryId: entry.id };
  return finish({ ...books, ...ledger }, command.type, { ...deposit, uses: [...deposit.uses, used] }, covered(invoice, amount), entry);
}

function takeBackUse(books: Books, command: Extract<DepositCommand, { type: "take_back_deposit_use" }>, context: Context): Result<Applied> {
  const found = findDeposit(books, command);
  if (!found.ok) return found;
  const deposit = found.value;
  const used = findById(deposit.uses, command.useId);
  const invoice = used && findById(books.invoices, used.invoiceId);
  const entry = used && findById(books.journal, used.entryId);
  if (!used || !invoice || !entry) return fail("not_found", "This deposit is not used there.");
  // What was left of it is already a loss.
  if (invoice.state !== "ISSUED") return fail("wrong_state", "This invoice is closed, so the deposit stays on it.");
  const posted = post(
    books,
    {
      postingDate: dateOf(context.now), source: { type: "REVERSAL", id: invoice.id }, description: `Reversal of ${entry.description}`, lines: reversedLines(entry.lines),
      actorId: context.actorId, idempotencyKey: `reverse-${entry.id}`, reversesId: entry.id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const uses = deposit.uses.filter(({ id }) => id !== used.id);
  return finish({ ...books, ...posted.value.ledger }, command.type, { ...deposit, uses, owedOn: refundDay([deposit], posted.value.entry.postingDate) }, covered(invoice, subtract(ZERO, used.amount)), posted.value.entry);
}

export const applyDepositCommand = (books: Books, command: DepositCommand, context: Context): Result<Applied> =>
  command.type === "use_deposit" ? putOn(books, command, context) : takeBackUse(books, command, context);
