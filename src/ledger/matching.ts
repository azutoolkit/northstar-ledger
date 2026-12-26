import { directAccounts, findAccount } from "./accounts";
import { type BankLine, type BankMatch, type BillPayment, type ClearingItem, counterpartOf, itemLabel, netOf, sideOf, sizeOf, waitingItems } from "./bank";
import { type Books, amountDue, customerName, findById, vendorName } from "./books";
import { type IsoDate, daysBetween } from "./calendar";
import { depositLeft, openDeposits } from "./deposits";
import { invoiceDue, invoiceNumber } from "./invoices";
import { type Cents, cents, formatMoney, subtract, sumBy } from "./money";
import { type PaymentRun, reservedIn } from "./payment-runs";
import { type Payout, SERVICE_NAMES, contentsOf, isReady, waitingPayouts } from "./payouts";
import { newestFirst, placeOfLine } from "./order";
import { creditLeft, openCredits } from "./vendor-credits";

export interface Suggestion {
  readonly match: BankMatch;
  readonly reason: string;
  /** One possible answer and nothing left over: safe to post without a person. */
  readonly isExact: boolean;
}

type KeptDeposit = NonNullable<Extract<BankMatch, { kind: "invoices" }>["deposit"]>;

/** The most a deposit may fall short and still be called a fee. Beyond it, something else is wrong. */
export const MAX_FEE_PERCENT = 10;

export const isPlausibleFee = (fee: Cents, gross: Cents): boolean => fee >= 0 && fee * 100 <= gross * MAX_FEE_PERCENT;

const plain = (text: string): string => text.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

/** Banks shorten and shout names, so the first word is what can be relied on. */
const mentions = (line: BankLine, name: string): boolean => {
  const first = plain(name).split(" ")[0];
  return first !== undefined && first !== "" && plain(line.description).split(" ").includes(first);
};

const clearing = (items: readonly ClearingItem[], reason: string, isExact: boolean, acceptFee = false): Suggestion => ({
  match: { kind: "clearing", itemIds: items.map((item) => item.id), acceptFee }, reason, isExact,
});

const listed = (words: readonly string[]): string => new Intl.ListFormat("en-US").format(words);

const payoutsLike = (books: Books, line: BankLine): readonly Payout[] => waitingPayouts(books).filter(({ amount }) => amount === line.amount);

/** One that still waits for somebody is not suggested, because it could not be matched. */
function fromPayouts(books: Books, line: BankLine): Suggestion | null {
  const same = payoutsLike(books, line);
  const ready = same.filter((payout) => isReady(contentsOf(books, payout)));
  const payout = ready.find(({ service }) => mentions(line, SERVICE_NAMES[service])) ?? ready[0];
  if (!payout) return null;
  const isOnly = same.length === 1 && !isContested(books, line) && !waitingItems(books).some((item) => item.side === sideOf(line) && netOf(item) === sizeOf(line));
  const reason = isOnly ? `The exact amount of a ${SERVICE_NAMES[payout.service]} payout` : `One of several with this amount`;
  return { match: { kind: "payout", payoutId: payout.id }, reason, isExact: isOnly };
}

/** What each payment run still has on its way to the bank, for those that pay several bills. */
const runsOnTheWay = (books: Books): readonly { readonly run: PaymentRun; readonly items: readonly ClearingItem[] }[] => {
  const waiting = waitingItems(books);
  return books.paymentRuns.flatMap((run) => {
    const paid = new Set(run.items.map(({ paymentId }) => paymentId));
    const items = waiting.filter(({ id }) => paid.has(id));
    return items.length > 1 ? [{ run, items }] : [];
  });
};

const runsLike = (books: Books, line: BankLine) => (sideOf(line) === "in" ? [] : runsOnTheWay(books).filter(({ items }) => sumBy(items, netOf) === sizeOf(line)));

/** Most banks show a file as one line. */
function fromRuns(books: Books, line: BankLine): Suggestion | null {
  const like = runsLike(books, line);
  const [first] = like;
  if (!first) return null;
  const isOnly = like.length === 1 && payoutsLike(books, line).length === 0 && !waitingItems(books).some((item) => item.side === "out" && netOf(item) === sizeOf(line));
  return clearing(first.items, isOnly ? `Everything in payment ${first.run.number}` : `One of several with this amount`, isOnly);
}

const DAYS_TO_COME_BACK = 60;
/** A file may have been written down some days after it went to the bank. */
const DAYS_LATE = 5;

/** Payments to vendors of this amount that this may be about, even if nobody matched yet what took them. */
const maybeBack = (books: Books, line: BankLine): readonly BillPayment[] =>
  books.billPayments.filter(
    ({ via, amount, returnedOn, on }) =>
      via !== "PLAID" && amount === line.amount && returnedOn === undefined && daysBetween(on, line.on) >= -DAYS_LATE && daysBetween(on, line.on) <= DAYS_TO_COME_BACK,
  );

/** Payments to vendors that this may bring back: of this amount, taken by the bank not long before. */
export const returnable = (books: Books, line: BankLine): readonly BillPayment[] => maybeBack(books, line).filter(({ bankLineId }) => bankLineId !== undefined);

/** Whether a line of this amount may also be a whole file, or a payment from one that came back. */
const isContested = (books: Books, line: BankLine): boolean => runsLike(books, line).length > 0 || maybeBack(books, line).some(({ via }) => via === "FILE");

/** What a bank calls a payment that did not arrive. */
const SAYS_RETURNED = /\b(return|returned|returns|reject|rejected|reversal|rtn)\b/;

function fromReturns(books: Books, line: BankLine): Suggestion | null {
  const nameOf = ({ billId }: BillPayment): string => vendorName(books, findById(books.bills, billId)?.vendorId ?? "");
  const like = returnable(books, line);
  const payment = like.find((one) => mentions(line, nameOf(one))) ?? (SAYS_RETURNED.test(plain(line.description)) ? like[0] : undefined);
  return payment ? { match: { kind: "returned", paymentId: payment.id }, reason: `A payment to ${nameOf(payment)} came back`, isExact: false } : null;
}

function fromClearing(books: Books, line: BankLine): Suggestion | null {
  const size = sizeOf(line);
  const items = waitingItems(books).filter((item) => item.side === sideOf(line));
  const same = items.filter((item) => netOf(item) === size);
  const named = items.filter((item) => mentions(line, item.name));
  const [only] = same;
  if (only && same.length === 1) {
    const isAlone = payoutsLike(books, line).length === 0 && !isContested(books, line);
    return clearing(same, `The exact amount ${only.side === "in" ? "expected from" : "sent to"} ${itemLabel(only)}`, isAlone);
  }
  const sameNamed = same.find((item) => named.includes(item));
  if (sameNamed) return clearing([sameNamed], `One of ${same.length} payments of this amount`, false);
  if (named.length > 1 && sumBy(named, netOf) === size) return clearing(named, `Adds up to ${named.length} payments`, false);
  const short = named.find((item) => {
    const fee = subtract(netOf(item), size);
    return item.side === "in" && fee > 0 && isPlausibleFee(subtract(item.amount, size), item.amount);
  });
  return short ? clearing([short], `${short.detail}, less a fee of ${formatMoney(subtract(short.amount, size))}`, false, true) : null;
}

/** An invoice or a bill with something left to pay. */
export interface OpenDocument {
  readonly id: string;
  readonly party: string;
  readonly number: string;
  readonly on: IsoDate;
  readonly dueDate: IsoDate;
  readonly due: Cents;
}

const openInvoices = (books: Books): readonly OpenDocument[] =>
  books.invoices.map((invoice) => ({
    id: invoice.id, party: customerName(books, invoice.customerId), number: invoiceNumber(invoice), on: invoice.issueDate, dueDate: invoice.dueDate, due: invoiceDue(invoice),
  }));

const openBills = (books: Books): readonly OpenDocument[] =>
  books.bills.map((bill) => ({
    id: bill.id, party: vendorName(books, bill.vendorId), number: bill.number, on: bill.billDate, dueDate: bill.dueDate, due: amountDue(bill),
  }));

/** What a bank line may pay, the first due first. */
export const openDocuments = (books: Books, line: BankLine): readonly OpenDocument[] =>
  (sideOf(line) === "in" ? openInvoices(books) : openBills(books))
    .filter((document) => document.due > 0 && document.on <= line.on && !reservedIn(books, document.id))
    .toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));

/** Credits a vendor may have paid out with this line, the oldest first. */
export const openCreditsFor = (books: Books, line: BankLine): readonly OpenDocument[] =>
  sideOf(line) === "out"
    ? []
    : openCredits(books)
        .filter(({ on }) => on <= line.on)
        .map((credit) => ({ id: credit.id, party: vendorName(books, credit.vendorId), number: credit.number, on: credit.on, dueDate: credit.on, due: creditLeft(credit) }))
        .toSorted((a, b) => a.on.localeCompare(b.on));

/** Deposits that customers may have got back with this line, the oldest first. */
export const openDepositsFor = (books: Books, line: BankLine): readonly OpenDocument[] =>
  sideOf(line) === "in"
    ? []
    : openDeposits(books)
        .filter(({ cameOn }) => cameOn <= line.on)
        .map((deposit) => ({ id: deposit.id, party: customerName(books, deposit.customerId), number: "", on: deposit.on, dueDate: deposit.on, due: depositLeft(deposit) }))
        .toSorted((a, b) => a.on.localeCompare(b.on));

/** Spreads a bank line over documents in the order given. What is left over stays owed. */
export function allocate(documents: readonly OpenDocument[], total: Cents): readonly { readonly document: OpenDocument; readonly amount: Cents }[] {
  let left: number = total;
  return documents.flatMap((document) => {
    const amount = cents(Math.min(left, document.due));
    left -= amount;
    return amount > 0 ? [{ document, amount }] : [];
  });
}

/** What is for no invoice can be kept as a deposit. */
export const paying = (line: BankLine, paid: ReturnType<typeof allocate>, deposit?: KeptDeposit): BankMatch =>
  sideOf(line) === "in"
    ? { kind: "invoices", allocations: paid.map(({ document, amount }) => ({ invoiceId: document.id, amount })), ...(deposit ? { deposit } : {}) }
    : { kind: "bills", allocations: paid.map(({ document, amount }) => ({ billId: document.id, amount })) };

export const payingBack = (paid: ReturnType<typeof allocate>): BankMatch => ({ kind: "paid_back", allocations: paid.map(({ document, amount }) => ({ depositId: document.id, amount })) });

export const refunding = (paid: ReturnType<typeof allocate>): BankMatch => ({ kind: "refunded", allocations: paid.map(({ document, amount }) => ({ creditId: document.id, amount })) });

const numberIn = (line: BankLine, { number }: OpenDocument): boolean => plain(number) !== "" && ` ${plain(line.description)} `.includes(` ${plain(number)} `);

/** A vendor sent back exactly what is left of a credit, or of all it gave. */
function fromCredits(books: Books, line: BankLine): Suggestion | null {
  const size = sizeOf(line);
  const open = openCreditsFor(books, line).filter((credit) => mentions(line, credit.party) || numberIn(line, credit));
  const one = open.find((credit) => credit.due === size);
  const all = open.every(({ party }) => party === open[0]?.party) && sumBy(open, ({ due }) => due) === size ? open : [];
  const paid = allocate(one ? [one] : all, size);
  const [first] = paid;
  if (!first) return null;
  const label = `${paid.length === 1 ? "credit" : "credits"} ${listed(paid.map(({ document }) => document.number))}`;
  return { match: refunding(paid), reason: `${first.document.party} paid out ${label}`, isExact: false };
}

function fromDocuments(books: Books, line: BankLine): Suggestion | null {
  const size = sizeOf(line);
  const open = openDocuments(books, line);
  const numbered = open.filter((document) => numberIn(line, document));
  const named = open.filter((document) => mentions(line, document.party));
  const sameAmount = named.find((document) => document.due === size);
  const candidates = numbered.length > 0 ? numbered : sameAmount ? [sameAmount] : named;
  if (candidates.length === 0 || size > sumBy(candidates, (document) => document.due)) return null;

  const paid = allocate(candidates, size);
  const word = sideOf(line) === "in" ? "invoice" : "bill";
  const label = `${paid.length === 1 ? word : `${word}s`} ${listed(paid.map(({ document }) => document.number))}`;
  const missing = subtract(sumBy(paid, ({ document }) => document.due), size);
  return {
    match: paying(line, paid),
    reason: missing > 0 ? `Pays ${label}, ${formatMoney(missing)} short` : `Pays ${label} in full`,
    isExact: false,
  };
}

/** The newest line with the same words, going the same way, that went straight to an account. */
export function lastLike(books: Pick<Books, "bankLines">, line: BankLine): BankLine | undefined {
  const words = plain(line.description);
  const like = books.bankLines.filter((other) => other.match?.how.kind === "account" && sideOf(other) === sideOf(line) && plain(other.description) === words);
  return newestFirst(like, placeOfLine)[0];
}

function fromHabit(books: Books, line: BankLine): Suggestion | null {
  const before = lastLike(books, line);
  return before?.match?.how.kind === "account" && findAccount(directAccounts(books.accounts), before.match.how.account) ? { match: before.match.how, reason: "The same as last time", isExact: false } : null;
}

/**
 * A line and the one that takes it back cancel each other out. While the first is matched, a person has to say which of the two
 * stands, so what took it back is not mistaken for a payment of the same amount.
 */
function fromCounterpart(books: Books, line: BankLine): Suggestion | null | undefined {
  const other = counterpartOf(books, line);
  if (other && !other.match) {
    return { match: { kind: "cancel", lineId: other.id }, reason: line.takesBack ? "The bank took a line back, and this undoes it" : "The bank took this back", isExact: false };
  }
  return line.takesBack === undefined ? undefined : null;
}

/** What a bank line most likely is, from what the books already know. Nothing here changes them. */
export function suggestMatch(books: Books, line: BankLine): Suggestion | null {
  const taken = fromCounterpart(books, line);
  return taken === undefined ? fromBooks(books, line) : taken;
}

/** Plaid puts the beginning of its number on the statement, so nothing else can be meant. */
function fromMarks(books: Books, line: BankLine): Suggestion | null {
  const words = plain(line.description).split(" ");
  const item = waitingItems(books).find(({ side, mark }) => side === sideOf(line) && mark !== undefined && words.includes(mark.toLowerCase()));
  return item && netOf(item) === sizeOf(line) ? clearing([item], "Plaid's number is on this line", true) : null;
}

function fromBooks(books: Books, line: BankLine): Suggestion | null {
  const settled = fromMarks(books, line) ?? fromPayouts(books, line) ?? fromRuns(books, line) ?? fromClearing(books, line);
  if (settled?.isExact) return settled;
  return fromReturns(books, line) ?? settled ?? fromCredits(books, line) ?? fromDocuments(books, line) ?? fromHabit(books, line);
}
