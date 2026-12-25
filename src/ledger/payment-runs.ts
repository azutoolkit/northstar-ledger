import { type Books, type Decision, type Vendor, findById, mayApprove } from "./books";
import type { IsoDate } from "./calendar";
import { type Cents, ZERO, add, cents, sumBy } from "./money";
import { payableAccount } from "./vendor-accounts";

/** How money leaves: in a file the company brings to its bank, or through Plaid. */
export type Way = "FILE" | "PLAID";

/** One bill in a payment run. It is reserved for as long as this is open. */
export interface PaymentItem {
  readonly billId: string;
  readonly vendorId: string;
  /** The number of the bill. */
  readonly number: string;
  /** Where the money goes. Another account of the vendor later stops the payment. */
  readonly accountId: string;
  readonly last4: string;
  readonly amount: Cents;
  /** Refused by whoever sends it, or dropped here before it was sent. */
  readonly status: "OPEN" | "PAID" | "RETURNED" | "REFUSED" | "DROPPED";
  readonly paymentId?: string;
  readonly reason?: string;
}

/** Bills that are paid together. */
export interface PaymentRun {
  readonly id: string;
  readonly number: number;
  readonly way: Way;
  /** Somebody still has to release it, it may be sent, it was sent, or it never will be. */
  readonly status: "PREPARED" | "RELEASED" | "SENT" | "CANCELLED";
  readonly preparedBy: string;
  readonly preparedAt: string;
  readonly releases: readonly Decision[];
  readonly releasedAt?: string;
  /** The day a file asks the bank to pay on. */
  readonly payOn?: IsoDate;
  readonly sentOn?: IsoDate;
  readonly items: readonly PaymentItem[];
  /** Why Plaid does not send what is still open. */
  readonly trouble?: string;
  readonly revision: number;
}

/** A bank file holds more, and nobody looks through more than this before releasing it. */
export const MOST_PAYMENTS = 100;

export const totalOf = ({ items }: Pick<PaymentRun, "items">): Cents => sumBy(items, ({ amount }) => amount);

/** The payment run a bill is in, while it may still be paid by it. */
export const reservedIn = (books: Books, billId: string): PaymentRun | undefined =>
  books.paymentRuns.find(({ items }) => items.some((item) => item.billId === billId && item.status === "OPEN"));

export const whyReserved = ({ number }: PaymentRun): string => `This bill is in payment ${number}, which was not sent yet. Cancel that first.`;

/** Vendors whose bank details changed after the payment was prepared. */
export const movedVendors = (books: Books, run: PaymentRun): readonly Vendor[] =>
  run.items.filter((item) => item.status === "OPEN" && payableAccount(books, item.vendorId)?.id !== item.accountId).flatMap((item) => findById(books.vendors, item.vendorId) ?? []);

const openAmount = ({ items }: PaymentRun): Cents => sumBy(items.filter(({ status }) => status === "OPEN"), ({ amount }) => amount);

const leavingPlaid = ({ paymentRuns }: Books): Cents => sumBy(paymentRuns.filter(({ way, status }) => way === "PLAID" && status === "RELEASED"), openAmount);

/** What has to move from the bank to Plaid before this much more can be paid from there. Null while nobody knows what lies there. */
export function missingAtPlaid(books: Books, amount: Cents): Cents | null {
  if (!books.plaid) return null;
  const { available, arriving } = books.plaid;
  return cents(Math.min(amount, Math.max(ZERO, add(leavingPlaid(books), amount) - available - arriving)));
}

/** Whether a payment leaves within minutes, and not when more money has arrived. */
export const isLeavingNow = ({ paymentRuns, plaid }: Books): boolean =>
  paymentRuns.some(
    ({ way, status, trouble, items }) => way === "PLAID" && status === "RELEASED" && !trouble && items.some((item) => item.status === "OPEN" && (!plaid || item.amount <= plaid.available)),
  );

const HOURS_TOGETHER = 24;

/**
 * Whether somebody besides `personId` has to release this. What they released alone within a day counts too, also when it was called
 * off since: a file may have been brought to the bank anyway. Where only one person may release payments, that person is enough.
 */
/** The yes of somebody who was removed since, or may only look now, counts no more. */
export const agreedBy = (books: Books, run: PaymentRun): number => run.releases.filter(({ by }) => books.people.some((person) => person.id === by && mayApprove(person))).length;

export function needsSecond(books: Books, run: PaymentRun, personId: string, now: string): boolean {
  if (books.people.filter(mayApprove).length < 2) return false;
  const since = Date.parse(now) - HOURS_TOGETHER * 3_600_000;
  const alone = books.paymentRuns.filter(({ id, releases, releasedAt }) => id !== run.id && releasedAt !== undefined && Date.parse(releasedAt) > since && releases.length === 1 && releases[0]?.by === personId);
  return add(totalOf(run), sumBy(alone, totalOf)) > books.policy.dualApprovalAbove;
}
