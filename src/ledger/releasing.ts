import type { BillPayment } from "./bank";
import { nextBankingDay } from "./banking-days";
import { type Bill, type Books, amountDue, findById, vendorName } from "./books";
import { type IsoDate, dateOf } from "./calendar";
import type { Applied, Context } from "./commands";
import { type JournalEntry, credit, debit, post } from "./journal";
import { type Cents, add, cents, formatMoney, sumBy } from "./money";
import { MOST_PAYMENTS, type PaymentItem, type PaymentRun, type Way, agreedBy, movedVendors, needsSecond, reservedIn, whyReserved } from "./payment-runs";
import { type Result, fail, ok } from "./result";
import { payableAccount } from "./vendor-accounts";

interface OnRun {
  readonly runId: string;
  readonly revision: number;
}

export interface Payable {
  readonly billId: string;
  readonly revision: number;
  readonly amount: Cents;
}

/** Pays vendors. Whatever leaves the company goes through these. */
export type PaymentCommand =
  | { readonly type: "prepare_payments"; readonly runId: string; readonly way: Way; readonly payments: readonly Payable[] }
  | (OnRun & { readonly type: "release_payments" })
  | (OnRun & { readonly type: "cancel_payments" })
  /** Somebody brought the file to the bank. */
  | (OnRun & { readonly type: "confirm_file"; readonly on: IsoDate });

export interface PaymentOutcome {
  readonly kind: "payments";
  readonly did: PaymentCommand["type"];
  readonly run: PaymentRun;
  readonly entries: readonly JournalEntry[];
}

function findRun(books: Books, { runId, revision }: OnRun): Result<PaymentRun> {
  const run = findById(books.paymentRuns, runId);
  if (!run) return fail("not_found", "This payment does not exist.");
  if (run.revision !== revision) return fail("stale", "This payment changed while you were looking. Review it again.");
  return ok(run);
}

export const saveRun = (books: Books, run: PaymentRun): Books => ({
  ...books,
  paymentRuns: books.paymentRuns.map((candidate) => (candidate.id === run.id ? run : candidate)),
});

function finish(books: Books, did: PaymentCommand["type"], before: PaymentRun, changes: Partial<PaymentRun>, entries: readonly JournalEntry[] = []): Result<Applied> {
  const run: PaymentRun = { ...before, ...changes, revision: before.revision + 1 };
  return ok({ books: saveRun(books, run), outcome: { kind: "payments", did, run, entries } });
}

/** Ten digits are all the format has room for, also for what a balanced file takes from the company. */
const MOST_IN_A_FILE = cents(99_999_999_99);

function itemFor(books: Books, { billId, revision, amount }: Payable, today: IsoDate): Result<PaymentItem> {
  const bill = findById(books.bills, billId);
  if (!bill) return fail("not_found", "One of these bills does not exist.");
  const name = `Bill ${bill.number} of ${vendorName(books, bill.vendorId)}`;
  if (bill.revision !== revision) return fail("stale", `${name} changed while you were looking. Review it again.`);
  if (bill.voided) return fail("wrong_state", `${name} was taken back.`);
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (amount > amountDue(bill)) return fail("overpaid", `Only ${formatMoney(amountDue(bill))} is still owed on bill ${bill.number}.`);
  if (bill.billDate > today) return fail("invalid_input", `${name} is dated in the future.`);
  const reserved = reservedIn(books, billId);
  if (reserved) return fail("wrong_state", whyReserved(reserved));
  const account = payableAccount(books, bill.vendorId);
  if (!account) return fail("bank_unverified", `Nobody has confirmed where ${vendorName(books, bill.vendorId)} is paid.`);
  return ok({ billId, vendorId: bill.vendorId, number: bill.number, accountId: account.id, last4: account.last4, amount, status: "OPEN" });
}

const NOT_SET_UP = { FILE: "Set up the bank file under Settings first.", PLAID: "Payments through Plaid are not set up." } as const satisfies Record<Way, string>;

function prepare(books: Books, { type, runId, way, payments }: Extract<PaymentCommand, { type: "prepare_payments" }>, { actorId, now }: Context): Result<Applied> {
  if (!books.ways.includes(way)) return fail("wrong_state", NOT_SET_UP[way]);
  if (payments.length === 0) return fail("invalid_input", "Choose the bills to pay.");
  if (payments.length > MOST_PAYMENTS) return fail("invalid_input", `Pay at most ${MOST_PAYMENTS} bills at once.`);
  if (new Set(payments.map(({ billId }) => billId)).size !== payments.length) return fail("invalid_input", "The same bill is chosen twice.");
  if (findById(books.paymentRuns, runId)) return fail("stale", "This payment was prepared already.");
  if (way === "FILE" && sumBy(payments, ({ amount }) => amount) > MOST_IN_A_FILE) return fail("invalid_input", `A bank file takes at most ${formatMoney(MOST_IN_A_FILE)}. Prepare two payments.`);
  const items: PaymentItem[] = [];
  for (const payment of payments) {
    const item = itemFor(books, payment, dateOf(now));
    if (!item.ok) return item;
    items.push(item.value);
  }
  const run: PaymentRun = { id: runId, number: books.lastRun + 1, way, status: "PREPARED", preparedBy: actorId, preparedAt: now, releases: [], items, revision: 1 };
  return ok({ books: { ...books, paymentRuns: [...books.paymentRuns, run], lastRun: run.number }, outcome: { kind: "payments", did: type, run, entries: [] } });
}

/** One person's yes, or the second one. The money may leave after the last. */
function release(books: Books, command: Extract<PaymentCommand, { type: "release_payments" }>, { actorId, now }: Context): Result<Applied> {
  const found = findRun(books, command);
  if (!found.ok) return found;
  const run = found.value;
  if (run.status !== "PREPARED") return fail("already_decided", "This payment does not wait to be released.");
  const [moved] = movedVendors(books, run);
  if (moved) return fail("bank_unverified", `The bank details of ${moved.name} changed since. Cancel this payment and prepare it again.`);
  const gone = run.items.find(({ billId }) => findById(books.bills, billId)?.voided);
  if (gone) return fail("wrong_state", `Bill ${gone.number} was taken back. Cancel this payment and prepare it again.`);
  if (run.releases.some(({ by }) => by === actorId)) return fail("same_approver", "You already released this. It needs a second person.");
  const releases = [...run.releases, { by: actorId, at: now }];
  if (agreedBy(books, { ...run, releases }) < 2 && needsSecond(books, run, actorId, now)) return finish(books, command.type, run, { releases });
  return finish(books, command.type, run, { releases, status: "RELEASED", releasedAt: now, ...(run.way === "FILE" ? { payOn: nextBankingDay(dateOf(now)) } : {}) });
}

function cancel(books: Books, command: Extract<PaymentCommand, { type: "cancel_payments" }>, { now }: Context): Result<Applied> {
  const found = findRun(books, command);
  if (!found.ok) return found;
  const run = found.value;
  if (run.status === "SENT") return fail("wrong_state", "This was sent already.");
  if (run.status === "CANCELLED") return fail("already_decided", "This was cancelled already.");
  const { trouble: _over, ...rest } = run;
  const items = run.items.map((item): PaymentItem => (item.status === "OPEN" ? { ...item, status: "DROPPED" } : item));
  // Plaid sends one bill after the other, so some may have been paid.
  const isSent = items.some(({ paymentId }) => paymentId !== undefined);
  return finish(books, command.type, rest, isSent ? { status: "SENT", sentOn: dateOf(now), items } : { status: "CANCELLED", items });
}

/** The money is on its way: the bills are paid. The bank does not show a file yet, and never what left from Plaid. */
export function payItem(books: Books, run: PaymentRun, item: PaymentItem, on: IsoDate, { actorId, now }: Context): Result<{ readonly books: Books; readonly entry: JournalEntry; readonly item: PaymentItem }> {
  const bill = findById(books.bills, item.billId);
  if (!bill) return fail("not_found", "One of these bills does not exist.");
  const id = `paid-${run.id}-${bill.id}`;
  const posted = post(
    books,
    {
      postingDate: on, source: { type: "BILL_PAYMENT", id: bill.id }, description: `Payment to ${vendorName(books, bill.vendorId)}, bill ${bill.number}`,
      lines: [debit("2010", item.amount), credit(run.way === "PLAID" ? "1015" : "2020", item.amount)], actorId, idempotencyKey: id,
    },
    now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const payment: BillPayment = { id, billId: bill.id, on, amount: item.amount, entryId: entry.id, via: run.way };
  const paid: Bill = { ...bill, paid: add(bill.paid, item.amount), revision: bill.revision + 1 };
  return ok({
    books: { ...books, ...ledger, bills: books.bills.map((one) => (one.id === bill.id ? paid : one)), billPayments: [...books.billPayments, payment] },
    entry,
    item: { ...item, status: "PAID", paymentId: id },
  });
}

function confirmFile(books: Books, command: Extract<PaymentCommand, { type: "confirm_file" }>, context: Context): Result<Applied> {
  const found = findRun(books, command);
  if (!found.ok) return found;
  const run = found.value;
  if (run.way !== "FILE") return fail("wrong_state", "There is no file for this payment.");
  if (run.status !== "RELEASED" || !run.releasedAt) return fail("wrong_state", "Only a released file can have been sent.");
  if (command.on > dateOf(context.now)) return fail("invalid_input", "A payment cannot be dated in the future.");
  if (command.on < dateOf(run.releasedAt)) return fail("invalid_input", "This is before the payment was released.");
  let current = books;
  const items: PaymentItem[] = [];
  const entries: JournalEntry[] = [];
  for (const item of run.items) {
    const paid = payItem(current, run, item, command.on, context);
    if (!paid.ok) return paid;
    current = paid.value.books;
    items.push(paid.value.item);
    entries.push(paid.value.entry);
  }
  return finish(current, command.type, run, { status: "SENT", sentOn: command.on, items }, entries);
}

export function applyPaymentCommand(books: Books, command: PaymentCommand, context: Context): Result<Applied> {
  switch (command.type) {
    case "prepare_payments":
      return prepare(books, command, context);
    case "release_payments":
      return release(books, command, context);
    case "cancel_payments":
      return cancel(books, command, context);
    case "confirm_file":
      return confirmFile(books, command, context);
  }
}

/** Notes on its payment run that a payment came back, that it did not after all, or that somebody took it back because it never left. */
export function noteOnRun(books: Books, paymentId: string, status: "RETURNED" | "PAID" | "DROPPED"): Books {
  const run = books.paymentRuns.find(({ items }) => items.some((item) => item.paymentId === paymentId));
  if (!run) return books;
  const items = run.items.map((item): PaymentItem => (item.paymentId === paymentId ? { ...item, status } : item));
  return saveRun(books, { ...run, items, revision: run.revision + 1 });
}
