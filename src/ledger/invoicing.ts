import { findAccount, revenueAccounts, whyNot } from "./accounts";
import { type Books, customerName, findById } from "./books";
import { type IsoDate, dateOf } from "./calendar";
import type { Applied, Context } from "./commands";
import {
  type Invoice, type InvoiceItem, type InvoiceTerms, amountCredited, creditLines, invoiceDue, invoiceNumber, invoiceStatus, invoiceTotal, issueLines, paymentLines, writeOffLines,
} from "./invoices";
import { checkOwnersLimit } from "./limits";
import { type EntryDraft, type JournalEntry, post, reversedLines } from "./journal";
import { type Cents, add, formatMoney } from "./money";
import { type Result, fail, ok } from "./result";

/**
 * Whoever makes an invoice chooses its id, so its keys are kept apart from all others: they have a colon, which no id has.
 */
interface OnInvoice {
  readonly invoiceId: string;
  /** Zero for an invoice that does not exist yet. */
  readonly revision: number;
}

export type InvoiceCommand =
  | (OnInvoice & { readonly type: "save_invoice"; readonly terms: InvoiceTerms })
  | (OnInvoice & { readonly type: "finalize_invoice"; readonly terms: InvoiceTerms })
  | (OnInvoice & { readonly type: "record_payment"; readonly amount: Cents; readonly on: IsoDate })
  | (OnInvoice & { readonly type: "reverse_payment"; readonly paymentId: string })
  | (OnInvoice & { readonly type: "credit_invoice"; readonly amount: Cents; readonly reason: string })
  | (OnInvoice & { readonly type: "void_invoice" })
  | (OnInvoice & { readonly type: "write_off_invoice" });

export interface InvoiceOutcome {
  readonly kind: "invoice";
  readonly did: InvoiceCommand["type"];
  readonly invoice: Invoice;
  readonly entry?: JournalEntry;
}

const FIRST_NUMBER = 1001;
export const MAX_ITEMS = 50;
export const MAX_QUANTITY = 9_999;
/** With the limits above, no invoice can outgrow a safe whole number of cents. */
export const MAX_UNIT_PRICE = 9_999_999_999;

export function checkTerms(books: Books, terms: InvoiceTerms): Result<InvoiceTerms> {
  if (!findById(books.customers, terms.customerId)) return fail("invalid_input", "Choose a customer.");
  if (terms.items.length === 0 || terms.items.length > MAX_ITEMS) return fail("invalid_input", `An invoice has 1 to ${MAX_ITEMS} items.`);
  const allowed = revenueAccounts(books.accounts);
  for (const { description, quantity, unitPrice, account } of terms.items) {
    if (!description.trim()) return fail("invalid_input", "Every item needs a description.");
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_QUANTITY) return fail("invalid_input", "Quantities are whole numbers above zero.");
    if (!Number.isInteger(unitPrice) || unitPrice < 1 || unitPrice > MAX_UNIT_PRICE) return fail("invalid_input", "Prices must be above zero.");
    if (account && !findAccount(allowed, account)) return fail("invalid_input", whyNot(books.accounts, account, (name) => `An invoice cannot be for ${name}.`));
  }
  if (terms.taxBps !== 0 && terms.taxBps !== books.policy.salesTaxBps) return fail("invalid_input", "This is not the sales tax rate.");
  if (terms.dueDate < terms.issueDate) return fail("invalid_input", "The due date is before the invoice date.");
  return ok(terms);
}

export const tidyItems = (items: readonly InvoiceItem[]): readonly InvoiceItem[] =>
  items.map(({ description, quantity, unitPrice, account }) => ({
    description: description.trim(), quantity, unitPrice, ...(account && account !== "4010" ? { account } : {}),
  }));

function save(books: Books, invoice: Invoice): Books {
  const exists = books.invoices.some((candidate) => candidate.id === invoice.id);
  return {
    ...books,
    invoices: exists ? books.invoices.map((candidate) => (candidate.id === invoice.id ? invoice : candidate)) : [...books.invoices, invoice],
  };
}

function current(books: Books, { invoiceId, revision }: OnInvoice): Result<Invoice> {
  const invoice = findById(books.invoices, invoiceId);
  if (!invoice) return fail("not_found", "This invoice does not exist.");
  if (invoice.revision !== revision) return fail("stale", "This invoice changed while you were looking. Review it again.");
  return ok(invoice);
}

function issued(books: Books, command: OnInvoice): Result<Invoice> {
  const found = current(books, command);
  if (found.ok && found.value.state !== "ISSUED") return fail("wrong_state", "This invoice is not open.");
  return found;
}

/** The draft with new terms: an existing one, or the first version of one that does not exist yet. */
function draftWith(books: Books, command: OnInvoice & { readonly terms: InvoiceTerms }, context: Context): Result<Invoice> {
  const checked = checkTerms(books, command.terms);
  if (!checked.ok) return checked;
  const { customerId, issueDate, dueDate, taxBps } = command.terms;
  const terms: InvoiceTerms = { customerId, issueDate, dueDate, taxBps, items: tidyItems(command.terms.items) };
  if (command.revision === 0 && !findById(books.invoices, command.invoiceId)) {
    return ok({
      ...terms, id: command.invoiceId, number: null, state: "DRAFT", preparedBy: context.actorId, payments: [], credits: [], revision: 1,
    });
  }
  const found = current(books, command);
  if (!found.ok) return found;
  if (found.value.state !== "DRAFT") return fail("wrong_state", "A finalized invoice cannot be changed. Credit it instead.");
  return ok({ ...found.value, ...terms, revision: found.value.revision + 1 });
}

const labelOf = (books: Books, invoice: Invoice): string => `${customerName(books, invoice.customerId)}, invoice ${invoiceNumber(invoice)}`;

function postFor(
  books: Books,
  invoice: Invoice,
  draft: Pick<EntryDraft, "postingDate" | "description" | "lines" | "idempotencyKey" | "reversesId"> & { readonly type: EntryDraft["source"]["type"] },
  context: Context,
): Result<{ books: Books; entry: JournalEntry }> {
  const { type, ...rest } = draft;
  const posted = post(books, { ...rest, source: { type, id: invoice.id }, actorId: context.actorId }, context.now);
  if (!posted.ok) return posted;
  return ok({ books: { ...books, ...posted.value.ledger }, entry: posted.value.entry });
}

function finish(books: Books, did: InvoiceCommand["type"], invoice: Invoice, entry?: JournalEntry): Result<Applied> {
  return ok({ books: save(books, invoice), outcome: { kind: "invoice", did, invoice, ...(entry ? { entry } : {}) } });
}

function finalize(books: Books, command: Extract<InvoiceCommand, { type: "finalize_invoice" }>, context: Context): Result<Applied> {
  const draft = draftWith(books, command, context);
  if (!draft.ok) return draft;
  if (draft.value.issueDate > dateOf(context.now)) return fail("invalid_input", "An invoice cannot be dated in the future.");
  const number = Math.max(books.lastInvoice + 1, FIRST_NUMBER);
  const invoice: Invoice = { ...draft.value, number, state: "ISSUED" };
  const posted = postFor(
    books, invoice,
    { type: "INVOICE", postingDate: invoice.issueDate, description: labelOf(books, invoice), lines: issueLines(invoice), idempotencyKey: `invoice:${invoice.id}` },
    context,
  );
  if (!posted.ok) return posted;
  return finish({ ...posted.value.books, lastInvoice: number }, command.type, { ...invoice, entryId: posted.value.entry.id }, posted.value.entry);
}

function checkAmount(invoice: Invoice, amount: Cents): Result<Cents> {
  if (!Number.isInteger(amount) || amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  const due = invoiceDue(invoice);
  return amount > due ? fail("overpaid", `Only ${formatMoney(due)} is still owed.`) : ok(amount);
}

function recordPayment(books: Books, command: Extract<InvoiceCommand, { type: "record_payment" }>, context: Context): Result<Applied> {
  const found = issued(books, command);
  if (!found.ok) return found;
  const invoice = found.value;
  const amount = checkAmount(invoice, command.amount);
  if (!amount.ok) return amount;
  if (command.on > dateOf(context.now)) return fail("invalid_input", "A payment cannot be dated in the future.");
  if (command.on < invoice.issueDate) return fail("invalid_input", "The payment is dated before the invoice.");
  const id = `payment:${invoice.id}:${invoice.revision}`;
  const posted = postFor(
    books, invoice,
    { type: "CUSTOMER_PAYMENT", postingDate: command.on, description: `Payment from ${labelOf(books, invoice)}`, lines: paymentLines(amount.value), idempotencyKey: id },
    context,
  );
  if (!posted.ok) return posted;
  const { entry } = posted.value;
  const payment = { id, on: command.on, amount: amount.value, entryId: entry.id };
  return finish(posted.value.books, command.type, { ...invoice, payments: [...invoice.payments, payment], revision: invoice.revision + 1 }, entry);
}

/** Posts the opposite of an entry, dated today. The original stays as it was. */
function postReversal(books: Books, invoice: Invoice, entryId: string | undefined, context: Context): Result<{ books: Books; entry: JournalEntry }> {
  const entry = entryId === undefined ? undefined : findById(books.journal, entryId);
  if (!entry) return fail("not_found", "The entry behind this invoice is missing.");
  return postFor(
    books, invoice,
    {
      type: "REVERSAL", postingDate: dateOf(context.now), description: `Reversal of ${entry.description}`, lines: reversedLines(entry.lines),
      idempotencyKey: `reverse-${entry.id}`, reversesId: entry.id,
    },
    context,
  );
}

function reversePayment(books: Books, command: Extract<InvoiceCommand, { type: "reverse_payment" }>, context: Context): Result<Applied> {
  const found = issued(books, command);
  if (!found.ok) return found;
  const invoice = found.value;
  const payment = findById(invoice.payments, command.paymentId);
  if (!payment) return fail("not_found", "This payment is not on the invoice.");
  if (payment.bankLineId) return fail("not_reversible", "This payment is matched to the bank. Undo the match first.");
  if (payment.payoutId) return fail("not_reversible", "This payment is part of a payout, so it stays.");
  const posted = postReversal(books, invoice, payment.entryId, context);
  if (!posted.ok) return posted;
  const payments = invoice.payments.filter((candidate) => candidate.id !== payment.id);
  return finish(posted.value.books, command.type, { ...invoice, payments, revision: invoice.revision + 1 }, posted.value.entry);
}

function creditInvoice(books: Books, command: Extract<InvoiceCommand, { type: "credit_invoice" }>, context: Context): Result<Applied> {
  const found = issued(books, command);
  if (!found.ok) return found;
  const invoice = found.value;
  const amount = checkAmount(invoice, command.amount);
  if (!amount.ok) return amount;
  const reason = command.reason.trim();
  if (!reason) return fail("invalid_input", "Say why, so the next person understands.");
  // Several small ones count as the one they add up to.
  const allowed = checkOwnersLimit(books, context.actorId, add(amountCredited(invoice), amount.value));
  if (!allowed.ok) return allowed;
  const id = `credit:${invoice.id}:${invoice.revision}`;
  const on = dateOf(context.now);
  const posted = postFor(
    books, invoice,
    { type: "CREDIT_NOTE", postingDate: on, description: `Credit note for ${labelOf(books, invoice)}`, lines: creditLines(invoice, amount.value), idempotencyKey: id },
    context,
  );
  if (!posted.ok) return posted;
  const { entry } = posted.value;
  const note = { id, on, amount: amount.value, reason, entryId: entry.id };
  return finish(posted.value.books, command.type, { ...invoice, credits: [...invoice.credits, note], revision: invoice.revision + 1 }, entry);
}

/** Whether an invoice can be voided, and if not, why. */
export function voidable(invoice: Invoice): Result<Invoice> {
  if (invoice.reference !== undefined) return fail("wrong_state", "This invoice came with the opening balances. Credit it instead.");
  if (invoice.state === "VOID" || invoice.state === "WRITTEN_OFF") return fail("wrong_state", "This invoice is already closed.");
  if (invoice.payments.length > 0) return fail("wrong_state", "An invoice with a payment cannot be voided. Credit what is left.");
  if (invoice.deposited) return fail("wrong_state", "A deposit is used on this invoice. Take that back first.");
  if (amountCredited(invoice) > 0) return fail("wrong_state", "An invoice with a credit note cannot be voided. Credit what is left.");
  return ok(invoice);
}

function voidInvoice(books: Books, command: Extract<InvoiceCommand, { type: "void_invoice" }>, context: Context): Result<Applied> {
  const found = current(books, command);
  if (!found.ok) return found;
  const checked = voidable(found.value);
  if (!checked.ok) return checked;
  const closed: Invoice = { ...found.value, state: "VOID", revision: found.value.revision + 1 };
  // A draft never reached the ledger, so there is nothing to reverse.
  if (found.value.state === "DRAFT") return finish(books, command.type, closed);
  const allowed = checkOwnersLimit(books, context.actorId, invoiceTotal(found.value));
  if (!allowed.ok) return allowed;
  const posted = postReversal(books, found.value, found.value.entryId, context);
  return posted.ok ? finish(posted.value.books, command.type, closed, posted.value.entry) : posted;
}

function writeOff(books: Books, command: Extract<InvoiceCommand, { type: "write_off_invoice" }>, context: Context): Result<Applied> {
  const found = issued(books, command);
  if (!found.ok) return found;
  const invoice = found.value;
  const today = dateOf(context.now);
  if (invoiceStatus(invoice, today) !== "Overdue") return fail("wrong_state", "Only an overdue invoice can be written off.");
  // What was credited before counts too, or half could go each way.
  const allowed = checkOwnersLimit(books, context.actorId, add(amountCredited(invoice), invoiceDue(invoice)));
  if (!allowed.ok) return allowed;
  const posted = postFor(
    books, invoice,
    {
      type: "WRITE_OFF", postingDate: today, description: `Write-off of ${labelOf(books, invoice)}`, lines: writeOffLines(invoiceDue(invoice)),
      idempotencyKey: `write-off:${invoice.id}`,
    },
    context,
  );
  if (!posted.ok) return posted;
  return finish(posted.value.books, command.type, { ...invoice, state: "WRITTEN_OFF", revision: invoice.revision + 1 }, posted.value.entry);
}

export function applyInvoiceCommand(books: Books, command: InvoiceCommand, context: Context): Result<Applied> {
  switch (command.type) {
    case "save_invoice": {
      const draft = draftWith(books, command, context);
      return draft.ok ? finish(books, command.type, draft.value) : draft;
    }
    case "finalize_invoice":
      return finalize(books, command, context);
    case "record_payment":
      return recordPayment(books, command, context);
    case "reverse_payment":
      return reversePayment(books, command, context);
    case "credit_invoice":
      return creditInvoice(books, command, context);
    case "void_invoice":
      return voidInvoice(books, command, context);
    case "write_off_invoice":
      return writeOff(books, command, context);
  }
}
