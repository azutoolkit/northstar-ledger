import type { AccountCode } from "./accounts";
import { type Books, customerName, vendorName } from "./books";
import { type IsoDate, daysBetween } from "./calendar";
import { invoiceNumber } from "./invoices";
import { type JournalLine, balanceOf, credit, debit } from "./journal";
import type { Service } from "./payouts";
import { type Cents, ZERO, cents, subtract, sumBy } from "./money";
import type { Way } from "./payment-runs";

/** What a bank line turned out to be. */
export type BankMatch =
  /** Money already in the books that was on its way: customer payments, card sales or bill payments. */
  | { readonly kind: "clearing"; readonly itemIds: readonly string[]; readonly acceptFee: boolean }
  /** Customers paid, and nobody has recorded it yet. What is for no invoice is kept as a deposit. */
  | {
      readonly kind: "invoices"; readonly allocations: readonly { readonly invoiceId: string; readonly amount: Cents }[];
      /** With the request it pays, if there was one. */
      readonly deposit?: { readonly customerId: string; readonly amount: Cents; readonly requestId?: string };
    }
  /** Vendors were paid, and nobody has recorded it yet. */
  | { readonly kind: "bills"; readonly allocations: readonly { readonly billId: string; readonly amount: Cents }[] }
  /** Everything in a payout of a service. */
  | { readonly kind: "payout"; readonly payoutId: string }
  /** A payment to a vendor that did not arrive. */
  | { readonly kind: "returned"; readonly paymentId: string }
  /** A vendor paid credits out instead of having them used. */
  | { readonly kind: "refunded"; readonly allocations: readonly { readonly creditId: string; readonly amount: Cents }[] }
  /** Customers got deposits back. */
  | { readonly kind: "paid_back"; readonly allocations: readonly { readonly depositId: string; readonly amount: Cents }[] }
  /** Something with no document, such as a bank fee. */
  | { readonly kind: "account"; readonly account: AccountCode }
  /** The bank took a line back, and the two undo each other. Both carry this, and nothing is posted. */
  | { readonly kind: "cancel"; readonly lineId: string };

export type CreatedPayment = { readonly paymentId: string } & ({ readonly invoiceId: string } | { readonly billId: string });

export interface BankLine {
  readonly id: string;
  readonly on: IsoDate;
  /** Above zero came in, below zero went out. */
  readonly amount: Cents;
  readonly description: string;
  readonly match?: {
    readonly how: BankMatch;
    readonly by: string;
    readonly at: string;
    readonly entryIds: readonly string[];
    /** Payments this match recorded itself, so undoing it takes them back too. */
    readonly createdPayments: readonly CreatedPayment[];
  };
  /** The line that this one undoes, because the bank took it back. No line is ever removed. */
  readonly takesBack?: string;
  readonly revision: number;
}

/** A week of card sales. The processor says up front what it will keep. */
export interface CardBatch {
  readonly id: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly fee: Cents;
  readonly entryId: string;
  readonly bankLineId?: string;
}

/** A vendor payment that has been sent. */
export interface BillPayment {
  readonly id: string;
  readonly billId: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly entryId: string;
  readonly bankLineId?: string;
  /** How it was sent from here. Missing for one that was only written down. */
  readonly via?: Way;
  /** The day it came back. It pays nothing any more, and stays as part of what happened. */
  readonly returnedOn?: IsoDate;
  /** The bank line that brought it back. */
  readonly returnedLineId?: string;
  /** It was made by card or PayPal, who report it themselves. */
  readonly byCard?: true;
}

/**
 * Money between the bank and Plaid, which pays vendors from what lies there. Its id is Plaid's own, and the bank shows how that begins.
 */
export interface Sweep {
  readonly id: string;
  readonly on: IsoDate;
  /** Above zero went to Plaid, below zero came back. */
  readonly amount: Cents;
  readonly entryId: string;
  readonly bankLineId?: string;
  /** The day it turned out that it had not moved. */
  readonly failedOn?: IsoDate;
}

/** Money that has left one side and not yet shown up at the bank. */
export interface ClearingItem {
  readonly id: string;
  readonly side: "in" | "out";
  readonly name: string;
  readonly detail: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  /** The fee known before the money arrives. */
  readonly fee: Cents;
  /** The entry that sent it on its way. */
  readonly entryId: string;
  readonly bankLineId?: string | undefined;
  /** It lies at a service, and comes with a payout. */
  readonly service?: Service | undefined;
  /** What the bank writes on its line, and on no other. */
  readonly mark?: string;
}

/** How much of a sweep's id Plaid puts on a bank statement. */
const MARK_LENGTH = 8;

export function clearingItems(books: Books): readonly ClearingItem[] {
  const payments = books.invoices.flatMap((invoice) =>
    invoice.payments.map(({ id, on, amount, fee, entryId, bankLineId, service }): ClearingItem => ({
      id, side: "in", name: customerName(books, invoice.customerId), detail: `Invoice ${invoiceNumber(invoice)}`, on, amount, fee: fee ?? ZERO, entryId, bankLineId, service,
    })),
  );
  const cards = books.cardBatches.map(({ id, on, amount, fee, entryId, bankLineId }): ClearingItem => ({
    id, side: "in", name: "Card sales", detail: "Weekly payout", on, amount, fee, entryId, bankLineId,
  }));
  // Plaid pays from what lies there, so the bank never shows those.
  const bills = books.billPayments.filter(({ via }) => via !== "PLAID").map(({ id, billId, on, amount, entryId, bankLineId }): ClearingItem => {
    const bill = books.bills.find((candidate) => candidate.id === billId);
    return {
      id, side: "out", name: vendorName(books, bill?.vendorId ?? ""), detail: `Bill ${bill?.number ?? ""}`, on, amount, fee: ZERO, entryId, bankLineId,
    };
  });
  const sweeps = books.sweeps.filter(({ failedOn }) => failedOn === undefined).map(({ id, on, amount, entryId, bankLineId }): ClearingItem => ({
    id, side: amount > 0 ? "out" : "in", name: "Plaid", detail: amount > 0 ? "Money to pay vendors" : "Money that came back", on, amount: cents(Math.abs(amount)), fee: ZERO, entryId, bankLineId,
    mark: id.slice(0, MARK_LENGTH),
  }));
  return [...payments, ...cards, ...bills, ...sweeps].sort((a, b) => a.on.localeCompare(b.on));
}

/** "Oakline Grocers, invoice 1008" */
export const itemLabel = ({ name, detail }: ClearingItem): string => `${name}, ${detail.charAt(0).toLowerCase()}${detail.slice(1)}`;

/** What a bank line may settle by itself. What lies at a service is not in it: that comes with a payout. */
export const waitingItems = (books: Books): readonly ClearingItem[] =>
  clearingItems(books).filter(({ bankLineId, service }) => bankLineId === undefined && service === undefined);

export const sideOf = (line: BankLine): "in" | "out" => (line.amount > 0 ? "in" : "out");
export const sizeOf = (line: BankLine): Cents => cents(Math.abs(line.amount));
export const netOf = (item: ClearingItem): Cents => subtract(item.amount, item.fee);

/** The gap between what was expected and what the bank shows: above zero when it fell short. */
export const shortfallOf = (items: readonly ClearingItem[], line: BankLine): Cents => subtract(sumBy(items, netOf), sizeOf(line));

export const unmatchedLines = (books: Books): readonly BankLine[] => books.bankLines.filter((line) => !line.match);

/** What the bank took back after it was explained. Only a person can say what that means. */
export const takenBackLater = (books: Books): readonly { readonly line: BankLine; readonly taken: BankLine }[] =>
  books.bankLines.flatMap((line) => {
    const taken = line.takesBack !== undefined && !line.match ? books.bankLines.find(({ id }) => id === line.takesBack) : undefined;
    return taken?.match ? [{ line, taken }] : [];
  });

/** The line that this one takes back, or the one that takes this back. */
export const counterpartOf = (books: Books, line: BankLine): BankLine | undefined =>
  books.bankLines.find((other) => other.id === line.takesBack || other.takesBack === line.id);

/** What may take this line back although the bank does not say so: the nearest open one of the opposite amount. */
export const oppositeOf = (books: Books, line: BankLine): BankLine | undefined =>
  counterpartOf(books, line)
    ? undefined
    : books.bankLines
        .filter((other) => !other.match && other.amount + line.amount === 0 && !counterpartOf(books, other))
        .sort((one, two) => Math.abs(daysBetween(one.on, line.on)) - Math.abs(daysBetween(two.on, line.on)))[0];

/** What lies at Plaid, or is on its way there. */
export const moneyAtPlaid = (books: Books): Cents => balanceOf(books, "1015");

export const cashBalance = (books: Books): Cents => balanceOf(books, "1010");

/** Cash moves between clearing and the bank. What the processor or the bank kept is a fee. */
export function settlementLines(side: "in" | "out", gross: Cents, net: Cents): readonly JournalLine[] {
  if (side === "out") return [debit("2020", gross), credit("1010", net)];
  const fee = subtract(gross, net);
  return [debit("1010", net), ...(fee > 0 ? [debit("5030", fee)] : []), credit("1030", gross)];
}

export function directLines(line: BankLine, account: AccountCode): readonly JournalLine[] {
  const size = sizeOf(line);
  return line.amount > 0 ? [debit("1010", size), credit(account, size)] : [debit(account, size), credit("1010", size)];
}
