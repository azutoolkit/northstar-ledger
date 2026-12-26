import { waitingItems } from "./bank";
import { type VendorCredit, openCredits } from "./vendor-credits";
import { payoutsWithRest, waitingPayouts } from "./payouts";
import { type Bill, type Books, GROWING, type Proposal, type Slice, amountDue, mayApprove } from "./books";
import { type IsoDate, addDays } from "./calendar";
import { monthToClose } from "./closing";
import { invoiceDue } from "./invoices";
import { lastLike, returnable } from "./matching";
import { newestFirst, placeOfBill } from "./order";
import { type DepositRequest, openRequests } from "./deposit-requests";
import { type Deposit, openDeposits } from "./deposits";
import type { PaymentRun } from "./payment-runs";
import { countedAlongside, duplicateOf, recentBills, similarBills, similarCredits, similarProposals } from "./policy";

export type { Slice } from "./books";

/**
 * The books of a company that has traded for years are far too much to load. What matters now is not: the work that is
 * open, and whatever the rules look at to judge it. Every rule answers the same from that part as from the whole
 * (`working-set.test.ts` holds them to it). The server picks the same rows with SQL (`server/src/services/books/selection.cr`).
 */

/** Documents to show in full, by id. */
export type Roots = Partial<Record<"journal" | "bills" | "invoices" | "bankLines" | "proposals" | "vendorCredits" | "deposits" | "depositRequests", readonly string[]>>;

/** One document, as a drawer opens it. */
export interface Ref {
  readonly list: keyof Roots;
  readonly id: string;
}

export const EMPTY: Slice = { journal: [], bills: [], proposals: [], invoices: [], bankLines: [], cardBatches: [], billPayments: [], sweeps: [], payouts: [], movements: [], vendorCredits: [], deposits: [], depositRequests: [] };

class Selection {
  private readonly chosen = new Map<keyof Slice, Set<string>>(GROWING.map((list) => [list, new Set()]));

  constructor(private readonly books: Books) {}

  add(list: keyof Slice, items: readonly { readonly id: string }[]): void {
    const ids = this.chosen.get(list);
    for (const { id } of items) ids?.add(id);
  }

  /** Every entry these documents have posted. */
  private addPosted(ids: ReadonlySet<string | undefined>): void {
    this.add("journal", this.books.journal.filter((entry) => ids.has(entry.source.id)));
  }

  /** The entry a document came in with, which for an old one is the opening balances. */
  private addOrigins(documents: readonly { readonly entryId?: string }[]): void {
    const ids = new Set(documents.map((document) => document.entryId));
    this.add("journal", this.books.journal.filter((entry) => ids.has(entry.id)));
  }

  addInFull({ journal = [], bills = [], invoices = [], bankLines = [], proposals = [], vendorCredits = [], deposits = [], depositRequests = [] }: Roots): void {
    this.addEntries(new Set(journal));
    this.add("bills", this.books.bills.filter((bill) => bills.includes(bill.id)));
    this.add("billPayments", this.books.billPayments.filter((payment) => bills.includes(payment.billId)));
    this.add("invoices", this.books.invoices.filter((invoice) => invoices.includes(invoice.id)));
    this.addPosted(new Set([...bills, ...invoices]));
    this.addOrigins(this.books.bills.filter((bill) => bills.includes(bill.id)));
    this.addOrigins(this.books.invoices.filter((invoice) => invoices.includes(invoice.id)));
    this.addOnline(new Set(invoices));
    this.add("vendorCredits", this.books.vendorCredits.filter(({ uses }) => uses.some(({ billId }) => bills.includes(billId))));
    this.addCredits(this.books.vendorCredits.filter(({ id }) => vendorCredits.includes(id)));
    this.add("deposits", this.books.deposits.filter(({ uses }) => uses.some(({ invoiceId }) => invoices.includes(invoiceId))));
    this.addDeposits(this.books.deposits.filter(({ id }) => deposits.includes(id)));
    this.addRequests(this.books.depositRequests.filter(({ id }) => depositRequests.includes(id)));
    this.addBankLines(new Set(bankLines));
    this.addProposals(this.books.proposals.filter((proposal) => proposals.includes(proposal.id)));
  }

  /** With what they posted, and the bills they are used on. */
  private addCredits(credits: readonly VendorCredit[]): void {
    const used = new Set(credits.flatMap(({ uses }) => uses.map(({ billId }) => billId)));
    const refunded = new Set(credits.flatMap(({ refunds }) => refunds.map(({ entryId }) => entryId)));
    this.add("vendorCredits", credits);
    this.addPosted(new Set(credits.map(({ id }) => id)));
    this.add("journal", this.books.journal.filter(({ id }) => refunded.has(id)));
    this.add("bills", this.books.bills.filter(({ id }) => used.has(id)));
  }

  /** With the deposits that paid them, and money that was meant for them. */
  private addRequests(requests: readonly DepositRequest[]): void {
    const ids = new Set(requests.map(({ id }) => id));
    const paid = new Set(requests.map(({ depositId }) => depositId));
    this.add("depositRequests", requests);
    this.add("deposits", this.books.deposits.filter(({ id }) => paid.has(id)));
    this.add("movements", this.books.movements.filter(({ requestId }) => ids.has(requestId ?? "")));
  }

  private addRequestsPaidBy(depositIds: ReadonlySet<string | undefined>): void {
    this.add("depositRequests", this.books.depositRequests.filter(({ depositId }) => depositId !== undefined && depositIds.has(depositId)));
  }

  /** With what they posted, the invoices they are used on, and the requests they paid. */
  private addDeposits(deposits: readonly Deposit[]): void {
    const used = new Set(deposits.flatMap(({ uses }) => uses.map(({ invoiceId }) => invoiceId)));
    const posted = new Set(deposits.flatMap(({ entryId, uses, refunds }) => [entryId, ...[...uses, ...refunds].map((each) => each.entryId)]));
    this.add("deposits", deposits);
    this.add("journal", this.books.journal.filter(({ id }) => posted.has(id)));
    this.add("invoices", this.books.invoices.filter(({ id }) => used.has(id)));
    this.addRequestsPaidBy(new Set(deposits.map(({ id }) => id)));
  }

  /** With what they came from, and the entries they reverse or are reversed by. */
  private addEntries(ids: ReadonlySet<string>): void {
    const entries = this.books.journal.filter((entry) => ids.has(entry.id));
    const reversed = new Set(entries.map((entry) => entry.reversesId));
    this.add("journal", this.books.journal.filter((entry) => ids.has(entry.id) || reversed.has(entry.id) || ids.has(entry.reversesId ?? "")));
    const sources = new Set(entries.map((entry) => entry.source.id));
    const bills = this.books.bills.filter((bill) => sources.has(bill.id));
    const credits = this.books.vendorCredits.filter(({ id }) => sources.has(id));
    const decided = new Set([...bills, ...credits].flatMap(({ proposalId }) => proposalId ?? []));
    this.add("vendorCredits", credits);
    this.add("bills", bills);
    this.add("proposals", this.books.proposals.filter((proposal) => decided.has(proposal.id)));
    this.add("invoices", this.books.invoices.filter((invoice) => sources.has(invoice.id)));
    this.add("bankLines", this.books.bankLines.filter((line) => sources.has(line.id)));
    this.addMovements(this.books.movements.filter((movement) => sources.has(movement.id)));
  }

  /** The payouts that payments of these invoices are in, and what else moved because of them. */
  private addOnline(invoiceIds: ReadonlySet<string>): void {
    const paidOut = new Set(this.books.invoices.filter(({ id }) => invoiceIds.has(id)).flatMap(({ payments }) => payments.map(({ payoutId }) => payoutId)));
    this.add("payouts", this.books.payouts.filter(({ id }) => paidOut.has(id)));
    this.add("movements", this.books.movements.filter(({ invoiceId }) => invoiceIds.has(invoiceId ?? "")));
  }

  /** With what they posted, their invoices, what was given back on those before, and what gives them back. */
  addMovements(movements: Books["movements"]): void {
    const about = new Set(movements.map(({ invoiceId }) => invoiceId));
    this.add("movements", movements);
    this.addPosted(new Set(movements.map(({ id }) => id)));
    this.add("invoices", this.books.invoices.filter(({ id }) => about.has(id)));
    this.add("movements", this.books.movements.filter(({ invoiceId }) => invoiceId !== undefined && about.has(invoiceId)));
    const deposited = new Set(movements.map(({ depositId }) => depositId));
    this.add("deposits", this.books.deposits.filter(({ id }) => deposited.has(id)));
    this.addRequestsPaidBy(deposited);
    const ids = new Set(movements.map(({ id }) => id));
    const asked = new Set(movements.map(({ requestId }) => requestId));
    this.add("movements", this.books.movements.filter(({ paymentId }) => ids.has(paymentId ?? "")));
    this.add("depositRequests", this.books.depositRequests.filter(({ id }) => asked.has(id)));
  }

  /** With all they contain, and the payout before each. */
  addPayouts(payouts: Books["payouts"]): void {
    const ids = new Set(payouts.map(({ id }) => id));
    const before = new Set(payouts.map(({ previousId }) => previousId));
    this.add("payouts", this.books.payouts.filter(({ id }) => ids.has(id) || before.has(id)));
    this.add("invoices", this.books.invoices.filter(({ payments }) => payments.some(({ payoutId }) => ids.has(payoutId ?? ""))));
    this.addMovements(this.books.movements.filter(({ payoutId }) => ids.has(payoutId ?? "")));
  }

  /** With what they settled, and the lines that take them back or that they take back. */
  private addBankLines(ids: ReadonlySet<string>): void {
    const lines = this.books.bankLines.filter((line) => ids.has(line.id));
    const isSettled = (item: { readonly bankLineId?: string }): boolean => ids.has(item.bankLineId ?? "");
    const posted = new Set(lines.flatMap((line) => line.match?.entryIds ?? []));
    const takenBack = new Set(lines.map((line) => line.takesBack));
    this.add("bankLines", lines);
    this.add("bankLines", this.books.bankLines.filter((line) => takenBack.has(line.id) || ids.has(line.takesBack ?? "")));
    this.addPosted(ids);
    this.add("journal", this.books.journal.filter((entry) => posted.has(entry.id)));
    this.add("invoices", this.books.invoices.filter((invoice) => invoice.payments.some(isSettled)));
    this.add("cardBatches", this.books.cardBatches.filter(isSettled));
    this.add("sweeps", this.books.sweeps.filter(isSettled));
    this.addPaidBills(this.books.billPayments.filter((payment) => isSettled(payment) || ids.has(payment.returnedLineId ?? "")));
    this.addPayouts(this.books.payouts.filter(isSettled));
    this.add("vendorCredits", this.books.vendorCredits.filter(({ refunds }) => refunds.some(({ lineId }) => ids.has(lineId))));
    const deposits = this.books.deposits.filter(({ lineId, refunds }) => ids.has(lineId ?? "") || refunds.some((paid) => ids.has(paid.lineId ?? "")));
    this.add("deposits", deposits);
    this.addRequestsPaidBy(new Set(deposits.map(({ id }) => id)));
  }

  addPaidBills(payments: Books["billPayments"]): void {
    const ids = new Set(payments.map((payment) => payment.billId));
    this.add("billPayments", payments);
    this.add("bills", this.books.bills.filter((bill) => ids.has(bill.id)));
  }

  /** With the bills they are judged by, and what they became. */
  private addProposals(proposals: readonly Proposal[]): void {
    const became = new Set(proposals.map((proposal) => proposal.billId ?? proposal.creditId));
    this.add("proposals", proposals);
    this.add("bills", this.books.bills.filter((bill) => became.has(bill.id)));
    this.add("vendorCredits", this.books.vendorCredits.filter(({ id }) => became.has(id)));
    this.addPosted(new Set([...became].filter((id) => id !== undefined)));
    for (const vendorId of new Set(proposals.map((proposal) => proposal.vendorId))) this.add("bills", recentBills(this.books, vendorId));
    // Where only one person may approve, nothing counts together.
    const canShare = this.books.people.filter(mayApprove).length > 1;
    for (const proposal of proposals) {
      const duplicate = duplicateOf(this.books, proposal);
      if (duplicate) this.add("bills", [duplicate]);
      this.add("bills", similarBills(this.books, proposal));
      this.add("vendorCredits", similarCredits(this.books, proposal));
      this.add("proposals", similarProposals(this.books, proposal));
      if (canShare) {
        const { same, spread, known } = countedAlongside(this.books, proposal);
        this.add("proposals", [...same, ...spread, ...known]);
      }
    }
  }

  get slice(): Slice {
    const pick = <T extends { readonly id: string }>(list: keyof Slice, items: readonly T[]): readonly T[] => {
      const ids = this.chosen.get(list);
      return items.filter((item) => ids?.has(item.id));
    };
    const { journal, bills, proposals, invoices, bankLines, cardBatches, billPayments, sweeps, payouts, movements, vendorCredits, deposits, depositRequests } = this.books;
    return {
      journal: pick("journal", journal),
      bills: pick("bills", bills),
      proposals: pick("proposals", proposals),
      invoices: pick("invoices", invoices),
      bankLines: pick("bankLines", bankLines),
      cardBatches: pick("cardBatches", cardBatches),
      billPayments: pick("billPayments", billPayments),
      sweeps: pick("sweeps", sweeps),
      payouts: pick("payouts", payouts),
      movements: pick("movements", movements),
      vendorCredits: pick("vendorCredits", vendorCredits),
      deposits: pick("deposits", deposits),
      depositRequests: pick("depositRequests", depositRequests),
    };
  }
}

/** Documents with everything their drawers show, and everything a command on them needs. */
export function closureOf(books: Books, roots: Roots): Slice {
  const selection = new Selection(books);
  selection.addInFull(roots);
  return selection.slice;
}

/** How long what was posted without a person stays at hand. */
const HOURS_AT_HAND = 48;

const monthOf = (date: IsoDate): string => date.slice(0, 7);
const monthBefore = (start: IsoDate): IsoDate => `${monthOf(addDays(start, -1))}-01` as IsoDate;

/** One bill per vendor and month, around the month to close: enough to see whose bill is missing. */
function billsAroundClosing(books: Books): readonly Bill[] {
  const closing = monthToClose(books.periods);
  if (!closing) return [];
  const from = monthBefore(monthBefore(closing.start));
  const months = Map.groupBy(
    newestFirst(books.bills, placeOfBill).filter((bill) => !bill.voided && bill.billDate >= from && bill.billDate <= closing.end),
    (bill) => `${bill.vendorId}/${monthOf(bill.billDate)}`,
  );
  return [...months.values()].flatMap((bills) => bills.slice(0, 1));
}

const DAYS_OF_PAYMENTS = 90;
const isRecent = ({ status, preparedAt }: PaymentRun, now: string): boolean =>
  status === "PREPARED" || status === "RELEASED" || Date.parse(preparedAt) >= Date.parse(now) - DAYS_OF_PAYMENTS * 24 * 3_600_000;

/** The part of the books that matters now. */
export function workingSet(books: Books, now: string): Books {
  const since = new Date(Date.parse(now) - HOURS_AT_HAND * 3_600_000).toISOString();
  const waiting = new Set(waitingItems(books).map((item) => item.id));
  const isWaiting = ({ id }: { readonly id: string }): boolean => waiting.has(id);
  const unmatched = books.bankLines.filter((line) => !line.match);
  const ids = (items: readonly { readonly id: string }[]): readonly string[] => items.map((item) => item.id);

  const selection = new Selection(books);
  selection.addInFull({
    proposals: ids(books.proposals.filter(({ status, decidedAt }) => status === "PENDING" || (status === "AUTO_APPLIED" && Date.parse(decidedAt ?? "") >= Date.parse(since)))),
    bills: ids(books.bills.filter((bill) => amountDue(bill) > 0)),
    invoices: ids(books.invoices.filter((invoice) => invoice.state === "DRAFT" || invoiceDue(invoice) > 0 || invoice.payments.some(({ bankLineId }) => bankLineId === undefined))),
    bankLines: ids(unmatched),
    vendorCredits: ids(openCredits(books)),
    deposits: ids(openDeposits(books)),
    depositRequests: ids(openRequests(books)),
  });
  selection.add("cardBatches", books.cardBatches.filter(isWaiting));
  selection.add("sweeps", books.sweeps.filter(isWaiting));
  selection.addPaidBills(books.billPayments.filter(isWaiting));
  selection.addPaidBills(unmatched.flatMap((line) => returnable(books, line)));
  selection.addPayouts([...waitingPayouts(books), ...payoutsWithRest(books)]);
  selection.addMovements(books.movements.filter(({ bankLineId }) => bankLineId === undefined));
  selection.add("bills", billsAroundClosing(books));
  selection.add("bankLines", unmatched.flatMap((line) => lastLike(books, line) ?? []));
  return { ...books, ...selection.slice, paymentRuns: books.paymentRuns.filter((run) => isRecent(run, now)) };
}

/** Lays more of the same books over a part of them. What both have is taken from the part, which is newer. */
export function withMore(books: Books, more: readonly Slice[]): Books {
  if (more.length === 0) return books;
  const joined = <T extends { readonly id: string }>(own: readonly T[], others: readonly (readonly T[])[]): readonly T[] => {
    const known = new Set(own.map((item) => item.id));
    const added = others.flat().filter((item) => !known.has(item.id) && known.add(item.id));
    return added.length > 0 ? [...own, ...added] : own;
  };
  return {
    ...books,
    journal: joined(books.journal, more.map((slice) => slice.journal)),
    bills: joined(books.bills, more.map((slice) => slice.bills)),
    proposals: joined(books.proposals, more.map((slice) => slice.proposals)),
    invoices: joined(books.invoices, more.map((slice) => slice.invoices)),
    bankLines: joined(books.bankLines, more.map((slice) => slice.bankLines)),
    cardBatches: joined(books.cardBatches, more.map((slice) => slice.cardBatches)),
    billPayments: joined(books.billPayments, more.map((slice) => slice.billPayments)),
    sweeps: joined(books.sweeps, more.map((slice) => slice.sweeps)),
    payouts: joined(books.payouts, more.map((slice) => slice.payouts)),
    movements: joined(books.movements, more.map((slice) => slice.movements)),
    vendorCredits: joined(books.vendorCredits, more.map((slice) => slice.vendorCredits)),
    deposits: joined(books.deposits, more.map((slice) => slice.deposits)),
    depositRequests: joined(books.depositRequests, more.map((slice) => slice.depositRequests)),
  };
}
