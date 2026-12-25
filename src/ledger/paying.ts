import type { BillPayment } from "./bank";
import { type Bill, type Books, amountDue, findById, vendorName } from "./books";
import { type IsoDate, dateOf } from "./calendar";
import type { Applied, Context } from "./commands";
import { type JournalEntry, type JournalLine, credit, debit, post, reversedLines } from "./journal";
import { type Cents, add, formatMoney, subtract } from "./money";
import { reservedIn, whyReserved } from "./payment-runs";
import { noteOnRun } from "./releasing";
import { type Result, fail, ok } from "./result";

interface OnBill {
  readonly billId: string;
  readonly revision: number;
}

/** Writes down a payment made elsewhere, and takes that back. Nothing here sends money. */
export type BillCommand =
  | (OnBill & { readonly type: "record_bill_payment"; readonly amount: Cents; readonly on: IsoDate })
  | (OnBill & { readonly type: "reverse_bill_payment"; readonly paymentId: string });

export interface BillOutcome {
  readonly kind: "bill";
  readonly did: BillCommand["type"];
  readonly bill: Bill;
  readonly payment: BillPayment;
  readonly entry: JournalEntry;
}

/** The money has been sent, but the bank does not show it yet. */
export const billPaymentLines = (amount: Cents): readonly JournalLine[] => [debit("2010", amount), credit("2020", amount)];

function openBill(books: Books, { billId, revision }: OnBill): Result<Bill> {
  const bill = findById(books.bills, billId);
  if (!bill) return fail("not_found", "This bill does not exist.");
  if (bill.revision !== revision) return fail("stale", "This bill changed while you were looking. Review it again.");
  if (bill.voided) return fail("wrong_state", "This bill was taken back.");
  return ok(bill);
}

function finish(books: Books, did: BillCommand["type"], bill: Bill, billPayments: Books["billPayments"], payment: BillPayment, entry: JournalEntry): Result<Applied> {
  const bills = books.bills.map((candidate) => (candidate.id === bill.id ? bill : candidate));
  return ok({ books: { ...books, bills, billPayments }, outcome: { kind: "bill", did, bill, payment, entry } });
}

function recordPayment(books: Books, command: Extract<BillCommand, { type: "record_bill_payment" }>, context: Context): Result<Applied> {
  const found = openBill(books, command);
  if (!found.ok) return found;
  const bill = found.value;
  const { amount, on } = command;
  const reserved = reservedIn(books, bill.id);
  if (reserved) return fail("wrong_state", whyReserved(reserved));
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (amount > amountDue(bill)) return fail("overpaid", `Only ${formatMoney(amountDue(bill))} is still owed.`);
  if (on > dateOf(context.now)) return fail("invalid_input", "A payment cannot be dated in the future.");
  if (on < bill.billDate) return fail("invalid_input", "The payment is dated before the bill.");
  const id = `paid-${bill.id}-${bill.revision}`;
  const posted = post(
    books,
    {
      postingDate: on, source: { type: "BILL_PAYMENT", id: bill.id }, description: `Payment to ${vendorName(books, bill.vendorId)}, bill ${bill.number}`,
      lines: billPaymentLines(amount), actorId: context.actorId, idempotencyKey: id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const payment: BillPayment = { id, billId: bill.id, on, amount, entryId: entry.id };
  const paid: Bill = { ...bill, paid: add(bill.paid, amount), revision: bill.revision + 1 };
  return finish({ ...books, ...ledger }, command.type, paid, [...books.billPayments, payment], payment, entry);
}

function reversePayment(books: Books, command: Extract<BillCommand, { type: "reverse_bill_payment" }>, context: Context): Result<Applied> {
  const found = openBill(books, command);
  if (!found.ok) return found;
  const bill = found.value;
  const payment = findById(books.billPayments, command.paymentId);
  if (!payment || payment.billId !== bill.id) return fail("not_found", "This payment is not on the bill.");
  if (payment.returnedOn) return fail("not_reversible", "This payment came back already.");
  if (payment.via === "PLAID") return fail("not_reversible", "This payment went out through Plaid. It is taken back when Plaid says that it came back.");
  if (payment.bankLineId) return fail("not_reversible", "This payment is matched to the bank. Undo the match first.");
  const entry = findById(books.journal, payment.entryId);
  if (!entry) return fail("not_found", "The entry behind this payment is missing.");
  const posted = post(
    books,
    {
      postingDate: dateOf(context.now), source: { type: "REVERSAL", id: bill.id }, description: `Reversal of ${entry.description}`,
      lines: reversedLines(entry.lines), actorId: context.actorId, idempotencyKey: `reverse-${entry.id}`, reversesId: entry.id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const owed: Bill = { ...bill, paid: subtract(bill.paid, payment.amount), revision: bill.revision + 1 };
  const payments = books.billPayments.filter((candidate) => candidate.id !== payment.id);
  return finish(noteOnRun({ ...books, ...posted.value.ledger }, payment.id, "DROPPED"), command.type, owed, payments, payment, posted.value.entry);
}

export const applyBillCommand = (books: Books, command: BillCommand, context: Context): Result<Applied> =>
  command.type === "record_bill_payment" ? recordPayment(books, command, context) : reversePayment(books, command, context);
