import { type AccountCode, accountName } from "./accounts";
import { type ClearingItem, unmatchedLines, waitingItems } from "./bank";
import { type Books, type Proposal, type Vendor, amountDue, findById, isCredit } from "./books";
import { type IsoDate, type Period, addDays, dateOf, daysBetween, monthName } from "./calendar";
import { depositLeft } from "./deposits";
import { type Invoice, invoiceDue } from "./invoices";
import { balanceOf } from "./journal";
import { type Cents, add, subtract, sumBy } from "./money";
import { type Movement, type Payout, heldAtServices, undecidedMovements, waitingPayouts } from "./payouts";
import { type Result, fail, ok } from "./result";
import { creditLeft } from "./vendor-credits";

/** Closes a month for good. What is corrected later goes into a month that is still open. */
export interface CloseCommand {
  readonly type: "lock_month";
  /** The first day of the month. */
  readonly start: IsoDate;
}

export interface CloseOutcome {
  readonly kind: "locked";
  readonly period: Period;
}

export interface Disagreement {
  readonly account: string;
  readonly ledger: Cents;
  readonly documents: Cents;
}

/** Accounts whose balance must equal the documents still open. For money at Plaid that takes every payment there ever was, so only the server looks. */
export function disagreements(books: Books): readonly Disagreement[] {
  const waiting = waitingItems(books);
  const onTheWay = (side: ClearingItem["side"]): Cents => sumBy(waiting.filter((item) => item.side === side), (item) => item.amount);
  const expected: readonly (readonly [AccountCode, Cents])[] = [
    ["1020", sumBy(books.invoices, invoiceDue)],
    ["1030", add(onTheWay("in"), heldAtServices(books))],
    ["2010", subtract(sumBy(books.bills, amountDue), sumBy(books.vendorCredits, creditLeft))],
    ["2020", onTheWay("out")],
    ["2300", sumBy(books.deposits, depositLeft)],
  ];
  return expected.flatMap(([code, documents]) => {
    const ledger = balanceOf(books, code);
    return ledger === documents ? [] : [{ account: accountName(books.accounts, code), ledger, documents }];
  });
}

/** How long a payment may take to reach the bank before somebody should look. */
const USUAL_DAYS_ON_THE_WAY = 5;

export interface OpenWork {
  readonly bills: readonly Proposal[];
  readonly drafts: readonly Invoice[];
  readonly bankLines: Books["bankLines"];
  readonly slowPayments: readonly ClearingItem[];
  readonly slowPayouts: readonly Payout[];
  /** Money at a service that is in no account yet. */
  readonly unexplained: readonly Movement[];
  /** Vendors who sent a bill in each of the two months before, and none for this one. */
  readonly missingBills: readonly Vendor[];
}

/** What a careful person would finish before closing the month. None of it stops them. */
export function openWork(books: Books, { start, end }: Period, today: IsoDate): OpenWork {
  const isSlow = ({ on }: { readonly on: IsoDate }): boolean => on <= end && daysBetween(on, today) > USUAL_DAYS_ON_THE_WAY;
  return {
    bills: books.proposals.filter((proposal) => proposal.status === "PENDING" && proposal.postingDate <= end),
    drafts: books.invoices.filter((invoice) => invoice.state === "DRAFT" && invoice.issueDate <= end),
    bankLines: unmatchedLines(books).filter((line) => line.on <= end),
    slowPayments: waitingItems(books).filter(isSlow),
    slowPayouts: waitingPayouts(books).filter(isSlow),
    unexplained: undecidedMovements(books).filter((movement) => movement.on <= end),
    missingBills: missingBills(books, start),
  };
}

const monthOf = (date: IsoDate): string => date.slice(0, 7);

function missingBills(books: Books, start: IsoDate): readonly Vendor[] {
  const before = addDays(start, -1);
  const usual = [monthOf(before), monthOf(addDays(before, -Number(before.slice(8))))];
  const seen = new Set([
    ...books.bills.filter((bill) => !bill.voided).map((bill) => `${bill.vendorId}/${monthOf(bill.billDate)}`),
    ...books.proposals.filter((proposal) => proposal.status === "PENDING" && !isCredit(proposal)).map((proposal) => `${proposal.vendorId}/${monthOf(proposal.billDate)}`),
  ]);
  return books.vendors.filter(({ id }) => usual.every((month) => seen.has(`${id}/${month}`)) && !seen.has(`${id}/${monthOf(start)}`));
}

/** Months are locked in order, so this is the one to work on. */
export const monthToClose = (periods: readonly Period[]): Period | undefined => periods.find((period) => period.status === "OPEN");

export function lockMonth(books: Books, command: CloseCommand, context: { readonly actorId: string; readonly now: string }): Result<{ books: Books; outcome: CloseOutcome }> {
  const period = books.periods.find((candidate) => candidate.start === command.start);
  if (!period) return fail("not_found", "This month does not exist.");
  if (findById(books.people, context.actorId)?.access !== "OWNER") return fail("not_allowed", "Only an owner can lock a month.");
  const name = monthName(period.start);
  if (period.status === "LOCKED") return fail("already_decided", `${name} is already locked.`);
  const earlier = monthToClose(books.periods);
  if (earlier && earlier.start < period.start) return fail("wrong_state", `Lock ${monthName(earlier.start)} first.`);
  if (dateOf(context.now) <= period.end) return fail("wrong_state", `${name} is not over yet.`);
  if (disagreements(books).length > 0) return fail("books_disagree", "The ledger and the documents disagree, so nothing can be locked.");
  const locked: Period = { ...period, status: "LOCKED" };
  return ok({ books: { ...books, periods: books.periods.map((one) => (one === period ? locked : one)) }, outcome: { kind: "locked", period: locked } });
}
