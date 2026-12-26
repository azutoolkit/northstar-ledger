import type { AccountCode } from "./accounts";
import { type Books, customerName, findById } from "./books";
import type { IsoDate } from "./calendar";
import { type Invoice, type InvoicePayment, invoiceNumber } from "./invoices";
import { type JournalLine, credit, debit } from "./journal";
import { type Cents, ZERO, add, cents, formatMoney, subtract, sumBy } from "./money";

/** Who takes payments for the company. The money lies there until they pay it out. */
export type Service = "square" | "paypal";

export const SERVICE_NAMES: Readonly<Record<Service, string>> = { square: "Square", paypal: "PayPal" };

/** What a service sent to the bank, or took back from it, in one line. */
export interface Payout {
  readonly id: string;
  readonly service: Service;
  readonly on: IsoDate;
  /** What the bank will show. Below zero, the service took it. */
  readonly amount: Cents;
  /** What stayed at the service. It is part of the payout after this one. */
  readonly left: Cents;
  /** The payout after this one has reached the bank, and what was left with it. */
  readonly passedOn?: true;
  /** The payout whose rest is in this one. */
  readonly previousId?: string;
  readonly status: "SENT" | "FAILED";
  readonly bankLineId?: string;
}

export type MovementKind =
  | "REFUND"
  | "DISPUTE"
  /** Only a fee, so nobody has to say what it was. */
  | "FEE"
  /** A payment that no invoice was waiting for. */
  | "PAYMENT"
  /** Money Northstar knows nothing about, such as sales from the company's own shop. */
  | "OTHER";

/** Money that moved at a service and is not a payment of an invoice. */
export interface Movement {
  readonly id: string;
  readonly service: Service;
  readonly kind: MovementKind;
  readonly on: IsoDate;
  /** Before the fee. Above zero, the service took it in for the company. */
  readonly amount: Cents;
  /** What the service kept for it. Below zero, it gave a fee back. */
  readonly fee: Cents;
  readonly invoiceId?: string;
  /** The deposit it became, or that it gives back. */
  readonly depositId?: string;
  /** The deposit request it was meant to pay, or gives back a payment of. */
  readonly requestId?: string;
  /** The movement whose money it gives back, when that was no payment of an invoice. */
  readonly paymentId?: string;
  readonly payoutId?: string;
  readonly bankLineId?: string;
  /** What a person said it was. Until then it is in no account. */
  readonly posted?: { readonly to: "return" | "deposit" | AccountCode; readonly entryId: string };
  readonly revision: number;
}

const KIND_NAMES: Readonly<Record<MovementKind, string>> = { REFUND: "refund", DISPUTE: "dispute", FEE: "fee", PAYMENT: "payment", OTHER: "money" };

/** "Square refund, Oakline Grocers, invoice 1008" */
export function movementLabel(books: Pick<Books, "invoices" | "customers" | "depositRequests">, { service, kind, invoiceId, requestId }: Movement): string {
  const invoice = invoiceId === undefined ? undefined : findById(books.invoices, invoiceId);
  const request = requestId === undefined ? undefined : findById(books.depositRequests, requestId);
  const about = invoice
    ? `, ${customerName(books, invoice.customerId)}, invoice ${invoiceNumber(invoice)}`
    : request ? `, ${customerName(books, request.customerId)}, deposit request ${request.number}` : "";
  return `${SERVICE_NAMES[service]} ${KIND_NAMES[kind]}${about}`;
}

/** Whether a person still has to say what it was. */
export const isUndecided = ({ amount, posted }: Movement): boolean => amount !== 0 && !posted;

export const undecidedMovements = ({ movements }: Pick<Books, "movements">): readonly Movement[] => movements.filter(isUndecided);

export interface PayoutContents {
  readonly payments: readonly { readonly invoice: Invoice; readonly payment: InvoicePayment }[];
  readonly movements: readonly Movement[];
  readonly previous?: Payout;
}

export function contentsOf(books: Pick<Books, "invoices" | "movements" | "payouts">, { id, previousId }: Payout): PayoutContents {
  const previous = previousId === undefined ? undefined : findById(books.payouts, previousId);
  return {
    payments: books.invoices.flatMap((invoice) => invoice.payments.filter((payment) => payment.payoutId === id).map((payment) => ({ invoice, payment }))),
    movements: books.movements.filter((movement) => movement.payoutId === id),
    ...(previous ? { previous } : {}),
  };
}

/** Everything the service kept. */
export const feesIn = ({ payments, movements }: PayoutContents): Cents =>
  add(sumBy(payments, ({ payment }) => payment.fee ?? ZERO), sumBy(movements, ({ fee }) => fee));

export const waitingPayouts = ({ payouts }: Pick<Books, "payouts">): readonly Payout[] =>
  payouts.filter(({ bankLineId, status }) => bankLineId === undefined && status === "SENT");

/** "14 payments and 1 refund, 312.40 in fees" */
export function payoutDetail(books: Pick<Books, "invoices" | "movements" | "payouts">, payout: Payout): string {
  const contents = contentsOf(books, payout);
  const others = contents.movements.filter(({ kind }) => kind !== "FEE").length;
  const parts = [
    ...(contents.payments.length > 0 ? [`${contents.payments.length} ${contents.payments.length === 1 ? "payment" : "payments"}`] : []),
    ...(others > 0 ? [`${others} other ${others === 1 ? "amount" : "amounts"}`] : []),
  ];
  const fees = feesIn(contents);
  return [parts.join(" and ") || "No payments", ...(fees !== 0 ? [`${formatMoney(fees)} in fees`] : [])].join(", ");
}

/** Whether nothing in it, and nothing before it, waits for anybody. */
export const isReady = ({ movements, previous }: PayoutContents): boolean => !movements.some(isUndecided) && (!previous || previous.bankLineId !== undefined);

const lineOf = (account: AccountCode, amount: Cents): readonly JournalLine[] =>
  amount === 0 ? [] : [amount > 0 ? debit(account, amount) : credit(account, subtract(ZERO, amount))];

/** The money reaches the bank, the fees are known, and AR Clearing is rid of both. A payout below zero does the opposite. */
export const payoutLines = (amount: Cents, fees: Cents): readonly JournalLine[] =>
  [...lineOf("1010", amount), ...lineOf("5030", fees), ...lineOf("1030", subtract(ZERO, add(amount, fees)))];

/** Payouts that left something behind, as long as the one after them has not reached the bank. */
export const payoutsWithRest = ({ payouts }: Pick<Books, "payouts">): readonly Payout[] =>
  payouts.filter(({ bankLineId, left, passedOn }) => bankLineId !== undefined && left !== 0 && !passedOn);

type Held = Pick<Books, "invoices" | "movements" | "payouts">;

const paymentsHeld = ({ invoices }: Held): readonly InvoicePayment[] =>
  invoices.flatMap((invoice) => invoice.payments.filter(({ service, bankLineId }) => service && bankLineId === undefined));
const movementsHeld = ({ movements }: Held): readonly Movement[] => movements.filter(({ bankLineId }) => bankLineId === undefined);
const restHeld = (books: Held): Cents => sumBy(payoutsWithRest(books), ({ left }) => left);

/** What lies at the services, as AR Clearing has it: before fees, and without what nobody has explained yet. */
export const heldAtServices = (books: Held): Cents =>
  cents(sumBy(paymentsHeld(books), ({ amount }) => amount) + sumBy(movementsHeld(books).filter(({ posted }) => posted), ({ amount }) => amount) + restHeld(books));

/** What will reach the bank of it, as far as anybody knows. */
export const comingFromServices = (books: Held): Cents =>
  cents(sumBy(paymentsHeld(books), ({ amount, fee }) => subtract(amount, fee ?? ZERO)) + sumBy(movementsHeld(books), ({ amount, fee }) => subtract(amount, fee)) + restHeld(books));
