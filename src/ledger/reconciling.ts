import { type AccountCode, directAccounts, findAccount, whyNot } from "./accounts";
import { type BankLine, type BankMatch, type BillPayment, type ClearingItem, type CreatedPayment, clearingItems, counterpartOf, directLines, settlementLines, shortfallOf, sideOf, sizeOf } from "./bank";
import { type Bill, type Books, amountDue, findById } from "./books";
import { type IsoDate, dateOf, isPeriodOpen } from "./calendar";
import type { Applied, Context } from "./commands";
import { payable } from "./deposit-requests";
import { keep, payBack, refundDay, refundable, refundedWith, removableDeposit, withoutDeposit, withoutPayBack } from "./deposits";
import { applyInvoiceCommand } from "./invoicing";
import { type JournalEntry, type JournalLine, credit, debit, post, reversedLines } from "./journal";
import { checkOwnersLimit } from "./limits";
import { MAX_FEE_PERCENT, isPlausibleFee } from "./matching";
import { type Cents, ZERO, add, cents, formatMoney, subtract, sumBy } from "./money";
import { applyBillCommand } from "./paying";
import { reservedIn, whyReserved } from "./payment-runs";
import { type Payout, SERVICE_NAMES, contentsOf, feesIn, isUndecided, payoutLines } from "./payouts";
import { noteOnRun } from "./releasing";
import { type Result, fail, ok } from "./result";
import { creditLeft, refund, withoutRefunds } from "./vendor-credits";

interface OnLine {
  readonly lineId: string;
  readonly revision: number;
}

export type BankCommand =
  | (OnLine & { readonly type: "match_bank_line"; readonly match: BankMatch })
  | (OnLine & { readonly type: "unmatch_bank_line" });

export interface BankOutcome {
  readonly kind: "bank";
  readonly did: BankCommand["type"];
  readonly line: BankLine;
  readonly entries: readonly JournalEntry[];
}

interface Settled {
  readonly books: Books;
  readonly entries: readonly JournalEntry[];
}

function findLine(books: Books, { lineId, revision }: OnLine): Result<BankLine> {
  const line = findById(books.bankLines, lineId);
  if (!line) return fail("not_found", "This bank line does not exist.");
  if (line.revision !== revision) return fail("stale", "This changed while you were looking. Review it again.");
  return ok(line);
}

const saveLine = (books: Books, line: BankLine): Books => ({
  ...books,
  bankLines: books.bankLines.map((candidate) => (candidate.id === line.id ? line : candidate)),
});

/** Points clearing items at the bank line that settled them, or frees them again. */
function mark(books: Books, itemIds: readonly string[], lineId: string | undefined): Books {
  const marked = <T extends { readonly id: string; readonly bankLineId?: string }>(item: T): T => {
    if (!itemIds.includes(item.id)) return item;
    const { bankLineId: _before, ...rest } = item;
    // The spread keeps every field of T but the optional one that is being replaced.
    return { ...rest, ...(lineId === undefined ? {} : { bankLineId: lineId }) } as T;
  };
  return {
    ...books,
    payouts: books.payouts.map(marked),
    movements: books.movements.map(marked),
    cardBatches: books.cardBatches.map(marked),
    billPayments: books.billPayments.map(marked),
    sweeps: books.sweeps.map(marked),
    invoices: books.invoices.map((invoice) =>
      invoice.payments.some((payment) => itemIds.includes(payment.id))
        ? { ...invoice, payments: invoice.payments.map(marked), revision: invoice.revision + 1 }
        : invoice,
    ),
  };
}

/**
 * The line's own day, or today when that month is locked: otherwise a line that was open then, or whose match was undone since,
 * could never be explained.
 */
const bookedOn = (books: Books, line: BankLine, { now }: Context): IsoDate => (isPeriodOpen(books.periods, line.on) ? line.on : dateOf(now));

function postLine(books: Books, line: BankLine, type: "SETTLEMENT" | "BANK", lines: readonly JournalLine[], context: Context, on = bookedOn(books, line, context)): Result<Settled> {
  const posted = post(
    books,
    {
      postingDate: on, source: { type, id: line.id }, description: line.description, lines, actorId: context.actorId,
      idempotencyKey: `${line.id}-r${line.revision}`,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  return ok({ books: { ...books, ...posted.value.ledger }, entries: [posted.value.entry] });
}

function checkItems(line: BankLine, items: readonly ClearingItem[], acceptFee: boolean): Result<readonly ClearingItem[]> {
  const size = formatMoney(sizeOf(line));
  if (items.some((item) => item.bankLineId !== undefined)) return fail("already_decided", "One of these is already matched.");
  if (items.some((item) => item.side !== sideOf(line))) return fail("invalid_input", "Money in cannot explain money out.");
  if (items.some((item) => item.service)) return fail("invalid_input", "One of these lies at a service. Match its payout instead.");
  const gross = sumBy(items, (item) => item.amount);
  const missing = shortfallOf(items, line);
  if (missing === 0) return ok(items);
  if (missing < 0) return fail("unbalanced", `These come to ${formatMoney(cents(-missing))} less than ${size}.`);
  if (sideOf(line) === "out") return fail("unbalanced", `These come to ${formatMoney(cents(missing))} more than ${size}.`);
  if (!isPlausibleFee(subtract(gross, sizeOf(line)), gross)) {
    return fail("unbalanced", `${formatMoney(cents(missing))} is missing. That is more than ${MAX_FEE_PERCENT}%, too much for a fee.`);
  }
  if (!acceptFee) return fail("unbalanced", `${formatMoney(cents(missing))} is missing. Accept it as a fee, or choose something else.`);
  return ok(items);
}

function settle(books: Books, line: BankLine, itemIds: readonly string[], acceptFee: boolean, context: Context): Result<Settled> {
  if (itemIds.length === 0) return fail("invalid_input", "Choose what this pays.");
  if (new Set(itemIds).size !== itemIds.length) return fail("invalid_input", "The same payment is chosen twice.");
  const items = clearingItems(books).filter((item) => itemIds.includes(item.id));
  if (items.length !== itemIds.length) return fail("not_found", "One of these payments no longer exists.");
  const checked = checkItems(line, items, acceptFee);
  if (!checked.ok) return checked;
  const gross = sumBy(items, (item) => item.amount);
  const allowed = checkOwnersLimit(books, context.actorId, acceptFee ? subtract(gross, sizeOf(line)) : ZERO);
  if (!allowed.ok) return allowed;
  const posted = postLine(books, line, "SETTLEMENT", settlementLines(sideOf(line), gross, sizeOf(line)), context);
  if (!posted.ok) return posted;
  return ok({ ...posted.value, books: mark(posted.value.books, itemIds, line.id) });
}

/** What paid no invoice stays with the company, and is owed to the customer. */
function settleAndKeep(books: Books, line: BankLine, paymentIds: readonly string[], { customerId, amount, requestId }: { readonly customerId: string; readonly amount: Cents; readonly requestId?: string }, context: Context): Result<Settled> {
  const paid = subtract(sizeOf(line), amount);
  const posted = postLine(books, line, "SETTLEMENT", [debit("1010", sizeOf(line)), ...(paid > 0 ? [credit("1030", paid)] : []), credit("2300", amount)], context);
  if (!posted.ok) return posted;
  const { entries } = posted.value;
  const [entry] = entries;
  if (!entry) return fail("not_found", "The entry behind this match is missing.");
  return ok({ books: keep(mark(posted.value.books, paymentIds, line.id), customerId, amount, { lineId: line.id }, line.on, line.revision, entry, requestId).books, entries });
}

/** One line of the bank for everything in a payout. The fees are known, so nobody has to accept them. */
function settlePayout(books: Books, line: BankLine, payoutId: string, context: Context): Result<Settled> {
  const payout = findById(books.payouts, payoutId);
  if (!payout) return fail("not_found", "This payout does not exist.");
  if (payout.bankLineId !== undefined) return fail("already_decided", "This payout is already matched.");
  if (payout.status === "FAILED") return fail("wrong_state", `${SERVICE_NAMES[payout.service]} could not send this payout.`);
  const contents = contentsOf(books, payout);
  if (contents.previous && contents.previous.bankLineId === undefined) return fail("wrong_state", "Match the payout before this one first.");
  if (contents.movements.some(isUndecided)) return fail("wrong_state", "Say first what the unexplained money in this payout is.");
  if (payout.amount !== line.amount) return fail("unbalanced", `This payout is ${formatMoney(payout.amount)}, and the bank shows ${formatMoney(line.amount)}.`);
  const posted = postLine(books, line, "SETTLEMENT", payoutLines(payout.amount, feesIn(contents)), context);
  if (!posted.ok) return posted;
  const ids = [payout.id, ...contents.payments.map(({ payment }) => payment.id), ...contents.movements.map(({ id }) => id)];
  return ok({ ...posted.value, books: passOn(mark(posted.value.books, ids, line.id), payout, true) });
}

/** Whether the rest of the payout before has gone with this one. */
const passOn = (books: Books, { previousId }: Payout, isGone: boolean): Books => ({
  ...books,
  payouts: books.payouts.map((candidate) => {
    if (candidate.id !== previousId) return candidate;
    const { passedOn: _before, ...rest } = candidate;
    return isGone ? { ...rest, passedOn: true } : rest;
  }),
});

interface Allocation {
  readonly id: string;
  readonly amount: Cents;
}

interface Paid {
  readonly books: Books;
  readonly entry: JournalEntry;
  readonly created: CreatedPayment;
}

function payInvoice(books: Books, line: BankLine, { id, amount }: Allocation, context: Context): Result<Paid> {
  const invoice = findById(books.invoices, id);
  if (!invoice) return fail("not_found", "One of these invoices does not exist.");
  const paid = applyInvoiceCommand(books, { type: "record_payment", invoiceId: id, revision: invoice.revision, amount, on: bookedOn(books, line, context) }, context);
  if (!paid.ok) return paid;
  const { outcome } = paid.value;
  const payment = outcome.kind === "invoice" ? outcome.invoice.payments.at(-1) : undefined;
  if (outcome.kind !== "invoice" || !outcome.entry || !payment) return fail("not_found", "The payment was not recorded.");
  return ok({ books: paid.value.books, entry: outcome.entry, created: { invoiceId: id, paymentId: payment.id } });
}

function payBill(books: Books, line: BankLine, { id, amount }: Allocation, context: Context): Result<Paid> {
  const bill = findById(books.bills, id);
  if (!bill) return fail("not_found", "One of these bills does not exist.");
  const paid = applyBillCommand(books, { type: "record_bill_payment", billId: id, revision: bill.revision, amount, on: bookedOn(books, line, context) }, context);
  if (!paid.ok) return paid;
  const { outcome } = paid.value;
  if (outcome.kind !== "bill") return fail("not_found", "The payment was not recorded.");
  return ok({ books: paid.value.books, entry: outcome.entry, created: { billId: id, paymentId: outcome.payment.id } });
}

/** Records a payment on each document, then settles them all with the one bank line. */
function payDocuments(
  books: Books,
  line: BankLine,
  what: "invoice" | "bill",
  allocations: readonly Allocation[],
  context: Context,
  deposit?: Extract<BankMatch, { kind: "invoices" }>["deposit"],
): Result<Settled & { readonly created: readonly CreatedPayment[] }> {
  const [side, record] = what === "invoice" ? (["in", payInvoice] as const) : (["out", payBill] as const);
  if (sideOf(line) !== side) return fail("invalid_input", what === "invoice" ? "Money going out does not pay an invoice." : "Money coming in does not pay a bill.");
  if (new Set(allocations.map((allocation) => allocation.id)).size !== allocations.length) return fail("invalid_input", `The same ${what} is chosen twice.`);
  if (deposit && !findById(books.customers, deposit.customerId)) return fail("invalid_input", "Choose whose deposit this is.");
  if (deposit && (!Number.isInteger(deposit.amount) || deposit.amount <= 0)) return fail("invalid_input", "The amount must be above zero.");
  const request = deposit?.requestId === undefined ? undefined : payable(books, deposit.requestId, deposit.customerId, deposit.amount);
  if (request && !request.ok) return request;
  const left = subtract(sizeOf(line), add(sumBy(allocations, (allocation) => allocation.amount), deposit?.amount ?? ZERO));
  if (left > 0) return fail("unbalanced", `${formatMoney(left)} is left to match.`);
  if (left < 0) return fail("unbalanced", `This is ${formatMoney(cents(-left))} more than the bank ${side === "in" ? "received" : "paid out"}.`);

  let current = books;
  const entries: JournalEntry[] = [];
  const created: CreatedPayment[] = [];
  for (const allocation of allocations) {
    const paid = record(current, line, allocation, context);
    if (!paid.ok) return paid;
    current = paid.value.books;
    entries.push(paid.value.entry);
    created.push(paid.value.created);
  }
  const paid = created.map(({ paymentId }) => paymentId);
  const settled = deposit ? settleAndKeep(current, line, paid, deposit, context) : settle(current, line, paid, false, context);
  if (!settled.ok) return settled;
  return ok({ books: settled.value.books, entries: [...entries, ...settled.value.entries], created });
}

function takeBack(books: Books, created: CreatedPayment, context: Context): Result<Applied> {
  const { paymentId } = created;
  if ("invoiceId" in created) {
    const revision = findById(books.invoices, created.invoiceId)?.revision ?? 0;
    return applyInvoiceCommand(books, { type: "reverse_payment", invoiceId: created.invoiceId, revision, paymentId }, context);
  }
  const revision = findById(books.bills, created.billId)?.revision ?? 0;
  return applyBillCommand(books, { type: "reverse_bill_payment", billId: created.billId, revision, paymentId }, context);
}

/** A payment to a vendor came back at the bank. The bill is owed again, and the payment stays as part of what happened. */
function bringBack(books: Books, line: BankLine, paymentId: string, context: Context): Result<Settled> {
  const payment = findById(books.billPayments, paymentId);
  const bill = payment && findById(books.bills, payment.billId);
  if (!payment || !bill) return fail("not_found", "This payment does not exist.");
  if (payment.returnedOn) return fail("already_decided", "This payment came back already.");
  if (payment.via === "PLAID") return fail("wrong_state", "What came back from this payment lies at Plaid.");
  if (payment.bankLineId === undefined) return fail("wrong_state", "Match the line that took this payment first.");
  if (payment.amount !== line.amount) return fail("unbalanced", `This payment was ${formatMoney(payment.amount)}, and the bank shows ${formatMoney(line.amount)}.`);
  const posted = postLine(books, line, "SETTLEMENT", [debit("1010", payment.amount), credit("2010", payment.amount)], context);
  if (!posted.ok) return posted;
  const { books: after, entries } = posted.value;
  return ok({ books: noteOnRun(owing(after, bill, { ...payment, returnedOn: line.on, returnedLineId: line.id }, subtract(bill.paid, payment.amount)), payment.id, "RETURNED"), entries });
}

const owing = (books: Books, bill: Bill, payment: BillPayment, paid: Cents): Books => ({
  ...books,
  bills: books.bills.map((one) => (one.id === bill.id ? { ...bill, paid, revision: bill.revision + 1 } : one)),
  billPayments: books.billPayments.map((one) => (one.id === payment.id ? payment : one)),
});

/** The payment arrived after all, unless the bill was paid some other way since. */
function sendAgain(books: Books, returned: BillPayment): Result<Books> {
  const { returnedOn: _on, returnedLineId: _line, ...payment } = returned;
  const bill = findById(books.bills, payment.billId);
  if (!bill) return fail("not_found", "The bill of this payment does not exist.");
  const reserved = reservedIn(books, bill.id);
  if (reserved) return fail("wrong_state", whyReserved(reserved));
  if (payment.amount > amountDue(bill)) return fail("wrong_state", `Bill ${bill.number} was paid again or taken back since, so this payment stays returned.`);
  return ok(noteOnRun(owing(books, bill, payment, add(bill.paid, payment.amount)), payment.id, "PAID"));
}

/** A vendor sent the money of its credits. */
function takeRefund(books: Books, line: BankLine, allocations: Extract<BankMatch, { kind: "refunded" }>["allocations"], context: Context): Result<Settled> {
  if (sideOf(line) !== "in") return fail("invalid_input", "Money going out does not pay a credit out.");
  if (new Set(allocations.map(({ creditId }) => creditId)).size !== allocations.length) return fail("invalid_input", "The same credit is chosen twice.");
  for (const { creditId, amount } of allocations) {
    const credit = findById(books.vendorCredits, creditId);
    if (!credit) return fail("not_found", "One of these credits does not exist.");
    if (line.on < credit.on) return fail("invalid_input", `Credit ${credit.number} is dated after this money came.`);
    if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
    if (amount > creditLeft(credit)) return fail("overpaid", `Only ${formatMoney(creditLeft(credit))} is left of credit ${credit.number}.`);
  }
  const left = subtract(sizeOf(line), sumBy(allocations, ({ amount }) => amount));
  if (left > 0) return fail("unbalanced", `${formatMoney(left)} is left to match.`);
  if (left < 0) return fail("unbalanced", `This is ${formatMoney(cents(-left))} more than the bank received.`);
  // Without this, credits typed in for several vendors would let anybody put a deposit on any account.
  const allowed = checkOwnersLimit(books, context.actorId, sumBy(allocations.filter(({ creditId }) => findById(books.vendorCredits, creditId)?.proposalId === undefined), ({ amount }) => amount));
  if (!allowed.ok) return allowed;
  const posted = postLine(books, line, "SETTLEMENT", [debit("1010", sizeOf(line)), credit("2010", sizeOf(line))], context);
  if (!posted.ok) return posted;
  const { entries } = posted.value;
  const [entry] = entries;
  if (!entry) return fail("not_found", "The entry behind this match is missing.");
  return ok({ books: allocations.reduce((current, { creditId, amount }) => refund(current, creditId, amount, line, entry), posted.value.books), entries });
}

/** Customers got back what they had paid ahead. */
function payDepositsBack(books: Books, line: BankLine, allocations: Extract<BankMatch, { kind: "paid_back" }>["allocations"], context: Context): Result<Settled> {
  if (sideOf(line) !== "out") return fail("invalid_input", "Money coming in does not pay a deposit back.");
  if (new Set(allocations.map(({ depositId }) => depositId)).size !== allocations.length) return fail("invalid_input", "The same deposit is chosen twice.");
  let back = ZERO;
  let on = bookedOn(books, line, context);
  for (const { depositId, amount } of allocations) {
    const deposit = refundable(books, depositId, amount, line.on);
    if (!deposit.ok) return deposit;
    back = add(back, refundedWith(deposit.value, amount));
    on = refundDay([deposit.value], on);
  }
  const left = subtract(sizeOf(line), sumBy(allocations, ({ amount }) => amount));
  if (left > 0) return fail("unbalanced", `${formatMoney(left)} is left to match.`);
  if (left < 0) return fail("unbalanced", `This is ${formatMoney(cents(-left))} more than the bank paid out.`);
  const allowed = checkOwnersLimit(books, context.actorId, back);
  if (!allowed.ok) return allowed;
  const posted = postLine(books, line, "SETTLEMENT", [debit("2300", sizeOf(line)), credit("1010", sizeOf(line))], context, on);
  if (!posted.ok) return posted;
  const { entries } = posted.value;
  const [entry] = entries;
  if (!entry) return fail("not_found", "The entry behind this match is missing.");
  return ok({ books: allocations.reduce((current, { depositId, amount }) => payBack(current, depositId, amount, { lineId: line.id }, line.revision, entry), posted.value.books), entries });
}

function postDirect(books: Books, line: BankLine, account: AccountCode, context: Context): Result<Settled> {
  if (!findAccount(directAccounts(books.accounts), account)) return fail("invalid_input", whyNot(books.accounts, account, (name) => `${name} only changes through its own documents.`));
  const allowed = checkOwnersLimit(books, context.actorId, sizeOf(line));
  if (!allowed.ok) return allowed;
  return postLine(books, line, "BANK", directLines(line, account), context);
}

/** The bank took one of these back, so together they are nothing. */
function cancel(books: Books, line: BankLine, otherId: string, { actorId, now }: Context): Result<Settled> {
  const other = findById(books.bankLines, otherId);
  if (!other) return fail("not_found", "The other bank line does not exist.");
  const known = counterpartOf(books, line);
  if (known?.id !== other.id) {
    if (known || counterpartOf(books, other) || line.amount + other.amount !== 0) return fail("invalid_input", "Only a line and the one that takes it back cancel each other out.");
    // Where only a person says that these belong together, this hides as much money as any other line put aside without a document.
    const allowed = checkOwnersLimit(books, actorId, sizeOf(line));
    if (!allowed.ok) return allowed;
  }
  if (other.match) return fail("wrong_state", "Undo the match of the other line first.");
  const how: BankMatch = { kind: "cancel", lineId: line.id };
  return ok({ books: saveLine(books, { ...other, match: { how, by: actorId, at: now, entryIds: [], createdPayments: [] }, revision: other.revision + 1 }), entries: [] });
}

function explain(books: Books, line: BankLine, how: BankMatch, context: Context): Result<Settled & { readonly created?: readonly CreatedPayment[] }> {
  switch (how.kind) {
    case "clearing":
      return settle(books, line, how.itemIds, how.acceptFee, context);
    case "invoices":
      return payDocuments(books, line, "invoice", how.allocations.map(({ invoiceId, amount }) => ({ id: invoiceId, amount })), context, how.deposit);
    case "bills":
      return payDocuments(books, line, "bill", how.allocations.map(({ billId, amount }) => ({ id: billId, amount })), context);
    case "payout":
      return settlePayout(books, line, how.payoutId, context);
    case "returned":
      return bringBack(books, line, how.paymentId, context);
    case "refunded":
      return takeRefund(books, line, how.allocations, context);
    case "paid_back":
      return payDepositsBack(books, line, how.allocations, context);
    case "account":
      return postDirect(books, line, how.account, context);
    case "cancel":
      return cancel(books, line, how.lineId, context);
  }
}

function match(books: Books, command: Extract<BankCommand, { type: "match_bank_line" }>, context: Context): Result<Applied> {
  const found = findLine(books, command);
  if (!found.ok) return found;
  if (found.value.match) return fail("already_decided", "This bank line is already matched.");
  const explained = explain(books, found.value, command.match, context);
  if (!explained.ok) return explained;
  const { entries, created = [] } = explained.value;
  const line: BankLine = {
    ...found.value,
    match: { how: command.match, by: context.actorId, at: context.now, entryIds: entries.map((entry) => entry.id), createdPayments: created },
    revision: found.value.revision + 1,
  };
  return ok({ books: saveLine(explained.value.books, line), outcome: { kind: "bank", did: command.type, line, entries } });
}

function withoutMatch(matched: BankLine): BankLine {
  const { match: _before, ...line } = matched;
  return { ...line, revision: line.revision + 1 };
}

/** Reverses what the match posted, last step first. */
function unmatch(books: Books, command: Extract<BankCommand, { type: "unmatch_bank_line" }>, context: Context): Result<Applied> {
  const found = findLine(books, command);
  if (!found.ok) return found;
  const { match: made, ...rest } = found.value;
  if (!made) return fail("wrong_state", "This bank line is not matched.");
  if (made.how.kind === "cancel") {
    const other = findById(books.bankLines, made.how.lineId);
    const line = withoutMatch(found.value);
    return ok({ books: saveLine(other ? saveLine(books, withoutMatch(other)) : books, line), outcome: { kind: "bank", did: command.type, line, entries: [] } });
  }
  const settledPayout = books.payouts.find((payout) => payout.bankLineId === rest.id);
  if (settledPayout?.passedOn) return fail("wrong_state", "Undo the match of the payout after this one first.");
  if (books.billPayments.some(({ bankLineId, returnedLineId }) => bankLineId === rest.id && returnedLineId !== undefined)) {
    return fail("wrong_state", "A payment on this line came back. Undo the match of its return first.");
  }
  const kept = books.deposits.find(({ lineId, voided }) => lineId === rest.id && !voided);
  const removed = kept && removableDeposit(kept);
  if (removed && !removed.ok) return removed;
  const entry = findById(books.journal, made.entryIds.at(-1) ?? "");
  if (!entry) return fail("not_found", "The entry behind this match is missing.");
  const posted = post(
    books,
    {
      postingDate: dateOf(context.now), source: { type: "REVERSAL", id: rest.id }, description: `Reversal of ${entry.description}`,
      lines: reversedLines(entry.lines), actorId: context.actorId, idempotencyKey: `reverse-${entry.id}`, reversesId: entry.id,
    },
    context.now,
  );
  if (!posted.ok) return posted;

  const settledIds = [...clearingItems(books), ...books.payouts, ...books.movements].filter((item) => item.bankLineId === rest.id).map((item) => item.id);
  let current = withoutPayBack(withoutRefunds(mark({ ...books, ...posted.value.ledger }, settledIds, undefined), rest.id), entry.id, posted.value.entry.postingDate);
  if (kept) current = withoutDeposit(current, kept);
  if (settledPayout) current = passOn(current, settledPayout, false);
  const returned = current.billPayments.find(({ returnedLineId }) => returnedLineId === rest.id);
  if (returned) {
    const sent = sendAgain(current, returned);
    if (!sent.ok) return sent;
    current = sent.value;
  }
  const entries = [posted.value.entry];
  for (const created of made.createdPayments) {
    const undone = takeBack(current, created, context);
    if (!undone.ok) return undone;
    current = undone.value.books;
    const { outcome } = undone.value;
    if ((outcome.kind === "invoice" || outcome.kind === "bill") && outcome.entry) entries.push(outcome.entry);
  }
  const line = withoutMatch(found.value);
  return ok({ books: saveLine(current, line), outcome: { kind: "bank", did: command.type, line, entries } });
}

export const applyBankCommand = (books: Books, command: BankCommand, context: Context): Result<Applied> =>
  command.type === "match_bank_line" ? match(books, command, context) : unmatch(books, command, context);
