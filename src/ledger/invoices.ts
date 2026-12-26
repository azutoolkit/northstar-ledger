import type { AccountCode } from "./accounts";
import { type IsoDate, daysBetween } from "./calendar";
import { type JournalLine, credit, debit } from "./journal";
import { type Cents, ZERO, add, cents, share, subtract, sumBy } from "./money";
import type { Service } from "./payouts";

export interface Customer {
  readonly id: string;
  readonly name: string;
  readonly termsDays: number;
  /** Where invoices and reminders go. */
  readonly email?: string;
  /** Printed on their invoices, in a few lines. */
  readonly address?: string;
}

export interface InvoiceItem {
  readonly description: string;
  readonly quantity: number;
  readonly unitPrice: Cents;
  /** The revenue it is. Missing for Sales Revenue. */
  readonly account?: AccountCode;
}

/** What a draft may still change. After finalizing, nothing here moves again. */
export interface InvoiceTerms {
  readonly customerId: string;
  readonly issueDate: IsoDate;
  readonly dueDate: IsoDate;
  readonly items: readonly InvoiceItem[];
  readonly taxBps: number;
}

export interface InvoicePayment {
  readonly id: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly entryId: string;
  /** The bank line it arrived in. Until there is one, the money waits in AR Clearing. */
  readonly bankLineId?: string;
  /** Who took it, when the customer paid online. It reaches the bank in a payout. */
  readonly service?: Service;
  /** What the service kept. Missing until the service has worked it out. */
  readonly fee?: Cents;
  readonly payoutId?: string;
}

export interface CreditNote {
  readonly id: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly reason: string;
  readonly entryId: string;
}

export interface Invoice extends InvoiceTerms {
  readonly id: string;
  /** Given when it is finalized, so the sequence has no gaps. */
  readonly number: number | null;
  /** The number it had in the books kept before. It came with the opening balances. */
  readonly reference?: string;
  readonly state: "DRAFT" | "ISSUED" | "VOID" | "WRITTEN_OFF";
  readonly preparedBy: string;
  /** Why an agent drafted it, or why it did not go out by itself. */
  readonly note?: string;
  /** The repeating invoice it came from, and for which of its days. */
  readonly repeatingId?: string;
  readonly repeatedOn?: IsoDate;
  readonly payments: readonly InvoicePayment[];
  readonly credits: readonly CreditNote[];
  /** What deposits of the customer cover. Missing for none. */
  readonly deposited?: Cents;
  readonly entryId?: string;
  readonly revision: number;
}

export type InvoiceStatus = "Draft" | "Open" | "Partly paid" | "Overdue" | "Paid" | "Credited" | "Void" | "Written off";

type Priced = Pick<InvoiceTerms, "items" | "taxBps">;

export const itemTotal = ({ quantity, unitPrice }: InvoiceItem): Cents => cents(quantity * unitPrice);
export const subtotal = ({ items }: Priced): Cents => sumBy(items, itemTotal);
export const salesTax = (invoice: Priced): Cents => share(subtotal(invoice), invoice.taxBps, 10_000);
export const invoiceTotal = (invoice: Priced): Cents => add(subtotal(invoice), salesTax(invoice));

export const amountPaid = (invoice: Invoice): Cents => sumBy(invoice.payments, (payment) => payment.amount);
export const amountCredited = (invoice: Invoice): Cents => sumBy(invoice.credits, (note) => note.amount);

export const amountDeposited = ({ deposited }: Invoice): Cents => deposited ?? ZERO;

export const invoiceDue = (invoice: Invoice): Cents =>
  invoice.state === "ISSUED" ? subtract(invoiceTotal(invoice), add(add(amountPaid(invoice), amountDeposited(invoice)), amountCredited(invoice))) : ZERO;

export function invoiceStatus(invoice: Invoice, today: IsoDate): InvoiceStatus {
  if (invoice.state === "DRAFT") return "Draft";
  if (invoice.state === "VOID") return "Void";
  if (invoice.state === "WRITTEN_OFF") return "Written off";
  const isPaidAtAll = invoice.payments.length > 0 || amountDeposited(invoice) > 0;
  if (invoiceDue(invoice) === 0) return isPaidAtAll ? "Paid" : "Credited";
  if (daysBetween(invoice.dueDate, today) > 0) return "Overdue";
  return isPaidAtAll ? "Partly paid" : "Open";
}

const withoutZeros = (lines: readonly JournalLine[]): readonly JournalLine[] => lines.filter((line) => line.debit > 0 || line.credit > 0);

export const issueLines = (invoice: Priced): readonly JournalLine[] =>
  withoutZeros([debit("1020", invoiceTotal(invoice)), ...revenueLines(invoice), credit("2100", salesTax(invoice))]);

/** One line for each account, in the order of the items. */
function revenueLines({ items }: Priced): readonly JournalLine[] {
  const earned = new Map<AccountCode, Cents>();
  for (const item of items) earned.set(item.account ?? "4010", add(earned.get(item.account ?? "4010") ?? ZERO, itemTotal(item)));
  return [...earned].map(([account, amount]) => credit(account, amount));
}

/** The customer has paid, but the bank does not have it yet. */
export const paymentLines = (amount: Cents): readonly JournalLine[] => [debit("1030", amount), credit("1020", amount)];

/** Tax is worked out on everything returned so far, so several returns together give back exactly the tax charged. */
export function returnLines(invoice: Priced, before: Cents, amount: Cents, from: AccountCode): readonly JournalLine[] {
  const taxOn = (returned: Cents): Cents => share(returned, salesTax(invoice), invoiceTotal(invoice));
  const tax = subtract(taxOn(add(before, amount)), taxOn(before));
  return withoutZeros([debit("4020", subtract(amount, tax)), debit("2100", tax), credit(from, amount)]);
}

export const creditLines = (invoice: Invoice, amount: Cents): readonly JournalLine[] => returnLines(invoice, amountCredited(invoice), amount, "1020");

export const writeOffLines = (amount: Cents): readonly JournalLine[] => [debit("1025", amount), credit("1020", amount)];

/** What it is called. */
export const invoiceNumber = ({ number, reference }: Pick<Invoice, "number" | "reference">): string => reference ?? String(number);

export const invoiceLabel = (invoice: Pick<Invoice, "number" | "reference">): string =>
  invoice.number === null && invoice.reference === undefined ? "Draft invoice" : `Invoice ${invoiceNumber(invoice)}`;

/** A draft that was thrown away. It never reached the ledger, so no list mentions it. */
export const isDiscarded = (invoice: Pick<Invoice, "state" | "number" | "reference">): boolean =>
  invoice.state === "VOID" && invoice.number === null && invoice.reference === undefined;
