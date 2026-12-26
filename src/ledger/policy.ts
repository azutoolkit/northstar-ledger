import { accountName, findAccount } from "./accounts";
import { isPeriodOpen } from "./calendar";
import { type Bill, type Books, type Proposal, type Vendor, findById, isCredit, mayApprove } from "./books";
import { type Cents, cents, formatMoney, sumBy } from "./money";
import { differInForm, plainNumber } from "./names";
import { newestFirst, placeOfBill } from "./order";
import type { VendorCredit } from "./vendor-credits";

export interface Signal {
  readonly id: "history" | "amount" | "account" | "expected" | "document";
  readonly label: string;
  readonly detail: string;
  readonly weight: number;
  readonly passed: boolean;
}

export type HardStop =
  | { readonly kind: "duplicate"; readonly bill: Bill }
  | { readonly kind: "duplicate_credit"; readonly credit: VendorCredit }
  | { readonly kind: "bank"; readonly onFile: string; readonly onBill: string }
  | { readonly kind: "period" };

/** What keeps a bill from posting by itself, though a person may approve it. */
export type Doubt =
  | { readonly kind: "no_account"; readonly onFile: string }
  | { readonly kind: "similar_bill"; readonly bill: Bill }
  | { readonly kind: "similar_credit"; readonly credit: VendorCredit }
  | { readonly kind: "similar_proposal"; readonly proposal: Proposal }
  | { readonly kind: "similar_vendor"; readonly vendor: Vendor }
  | { readonly kind: "split" }
  /** A person typed it in, so there is no document to compare it with. */
  | { readonly kind: "typed" }
  /** The one the last bill was charged to. */
  | { readonly kind: "retired_account"; readonly name: string };

/** Why one person is not enough: the amount, a changed bank account, or many bills added by the one who approves. */
export type SecondPerson = "amount" | "bank" | "own" | "spread";

/** 1: posts by itself. 2: a person decides. 3: stopped until something is resolved. */
export type Tier = 1 | 2 | 3;

export interface Assessment {
  readonly tier: Tier;
  readonly stops: readonly HardStop[];
  readonly doubts: readonly Doubt[];
  readonly signals: readonly Signal[];
  readonly confidence: number;
  readonly approvalsRequired: 1 | 2;
  readonly secondPerson: SecondPerson | null;
}

const FAMILIAR_BILLS = 3;
const USUAL_RANGE = 0.15;

const median = (amounts: readonly Cents[]): number => {
  const sorted = [...amounts].sort((a, b) => a - b);
  const middle = sorted.length >> 1;
  const upper = sorted[middle] ?? 0;
  return sorted.length % 2 === 1 ? upper : ((sorted[middle - 1] ?? 0) + upper) / 2;
};

/** What a vendor usually sends is what they sent lately. */
export const RECENT_BILLS = 12;

const billsOf = (books: Pick<Books, "bills">, vendorId: string): readonly Bill[] => books.bills.filter((bill) => bill.vendorId === vendorId && !bill.voided);

/**
 * A vendor's last bills that count, the newest first. One from the opening balances may be the rest of a larger bill, so it
 * says nothing about what is usual.
 */
export const recentBills = (books: Pick<Books, "bills">, vendorId: string): readonly Bill[] =>
  newestFirst(billsOf(books, vendorId).filter((bill) => !bill.opening), placeOfBill).slice(0, RECENT_BILLS);

const isAnother = (bill: Bill, proposal: Proposal): boolean => bill.proposalId !== proposal.id;

export const duplicateOf = (books: Pick<Books, "bills">, proposal: Proposal): Bill | undefined => {
  if (isCredit(proposal)) return undefined;
  const number = proposal.billNumber.toLowerCase();
  return billsOf(books, proposal.vendorId).find((bill) => bill.number.toLowerCase() === number && isAnother(bill, proposal));
};

const creditsLike = (books: Pick<Books, "vendorCredits">, proposal: Proposal): readonly VendorCredit[] =>
  isCredit(proposal) ? books.vendorCredits.filter((credit) => credit.vendorId === proposal.vendorId && !credit.voided && credit.proposalId !== proposal.id) : [];

const sameNumber = (credit: VendorCredit, proposal: Proposal): boolean => credit.number.toLowerCase() === proposal.billNumber.toLowerCase();

interface OnPaper {
  readonly number: string;
  readonly amount: Cents;
  readonly billDate: string;
}

const onPaper = (proposal: Proposal): OnPaper => ({ number: proposal.billNumber, amount: proposal.amount, billDate: proposal.billDate });

/** The same number written another way, or the same amount on the same day under another number. */
function isSimilar(one: OnPaper, other: OnPaper): boolean {
  const number = plainNumber(one.number);
  return (number !== "" && number === plainNumber(other.number)) || (one.amount === other.amount && one.billDate === other.billDate);
}

/** Bills of this vendor that may be the same one again. */
export const similarBills = (books: Pick<Books, "bills">, proposal: Proposal): readonly Bill[] =>
  isCredit(proposal) ? [] : billsOf(books, proposal.vendorId).filter((bill) => isAnother(bill, proposal) && isSimilar(onPaper(proposal), bill));

/** Credits of this vendor that may be, or are, the same one again. */
export const similarCredits = (books: Pick<Books, "vendorCredits">, proposal: Proposal): readonly VendorCredit[] =>
  creditsLike(books, proposal).filter((credit) => sameNumber(credit, proposal) || isSimilar(onPaper(proposal), { ...credit, billDate: credit.on }));

/** What may be the same as a credit somebody is typing in: one in the books, or one that waits. */
export function creditsLikeTyped(books: Pick<Books, "vendorCredits" | "proposals">, vendorId: string, typed: OnPaper): readonly string[] {
  if (typed.number.trim() === "") return [];
  const recorded = books.vendorCredits.filter((credit) => credit.vendorId === vendorId && !credit.voided && isSimilar(typed, { ...credit, billDate: credit.on }));
  const waiting = books.proposals.filter((proposal) => isCredit(proposal) && proposal.vendorId === vendorId && proposal.status === "PENDING" && isSimilar(typed, onPaper(proposal)));
  return [...recorded.map(({ number }) => number), ...waiting.map(({ billNumber }) => billNumber)];
}

/** Others that wait or were rejected and may be the same bill. */
export const similarProposals = (books: Pick<Books, "proposals">, proposal: Proposal): readonly Proposal[] =>
  books.proposals.filter(
    (other) =>
      other.id !== proposal.id && other.vendorId === proposal.vendorId && isCredit(other) === isCredit(proposal) && (other.status === "PENDING" || other.status === "REJECTED") &&
      isSimilar(onPaper(proposal), onPaper(other)),
  );

const SPLIT_WINDOW = 30 * 86_400_000;

/** What the same person brought in around then, from any vendor, and was posted. */
const addedAlongside = (books: Pick<Books, "proposals">, proposal: Proposal): readonly Proposal[] =>
  books.proposals.filter(
    (other) =>
      proposal.addedBy !== undefined && other.id !== proposal.id && other.addedBy === proposal.addedBy && isCredit(other) === isCredit(proposal) &&
      (other.status === "APPROVED" || other.status === "AUTO_APPLIED") &&
      Math.abs(Date.parse(other.receivedAt) - Date.parse(proposal.receivedAt)) <= SPLIT_WINDOW,
  );

/** The first bill of a vendor that somebody other than this person approved. Until there is one, only they say that the vendor is real. */
const approvedByAnother = (books: Pick<Books, "proposals">, vendorId: string, personId: string | undefined): Proposal | undefined =>
  books.proposals
    .filter((one) => one.vendorId === vendorId && !isCredit(one) && one.status === "APPROVED" && one.approvals.some(({ by }) => by !== personId))
    .reduce<Proposal | undefined>((first, one) => (first && first.id < one.id ? first : one), undefined);

/**
 * What counts together with this one when whoever added it approves it: what they brought in from the same vendor, and from
 * other vendors as long as nobody else has approved a bill of either. `known` are the bills that show who else has.
 */
export function countedAlongside(books: Pick<Books, "proposals">, proposal: Proposal) {
  const { addedBy, vendorId } = proposal;
  const alongside = addedBy ? addedAlongside(books, proposal) : [];
  const same = alongside.filter((other) => other.vendorId === vendorId);
  const known = addedBy ? approvedByAnother(books, vendorId, addedBy) : undefined;
  if (!addedBy || known) return { same, spread: [], known: known ? [known] : [] };
  const others = alongside.filter((other) => other.vendorId !== vendorId);
  const knownBy = new Map([...new Set(others.map((other) => other.vendorId))].map((id) => [id, approvedByAnother(books, id, addedBy)] as const));
  return { same, spread: others.filter((other) => !knownBy.get(other.vendorId)), known: [...knownBy.values()].flatMap((bill) => bill ?? []) };
}

export interface BankChanged {
  readonly from: string;
  readonly to: string;
}

/** The change of bank details this bill asks for, or made. A bill that names no account changes nothing. */
export function bankChangeOf(books: Pick<Books, "vendors">, proposal: Proposal): BankChanged | null {
  const vendor = findById(books.vendors, proposal.vendorId);
  const made = vendor?.bankChanges.find((change) => change.proposalId === proposal.id && !change.undone);
  if (made) return { from: made.from, to: proposal.bankLast4 };
  if (!vendor || proposal.status !== "PENDING" || proposal.bankLast4 === "" || proposal.bankLast4 === vendor.bankLast4) return null;
  return { from: vendor.bankLast4, to: proposal.bankLast4 };
}

/**
 * Why this bill needs two people, if it does. Somebody who brings in many bills of one vendor, or of vendors only they know,
 * cannot approve them alone once they pass the limit together. Where only one person may approve, that person is enough for all but the amount.
 */
export function whySecondPerson(books: Books, proposal: Proposal): SecondPerson | null {
  const { dualApprovalAbove } = books.policy;
  if (proposal.amount > dualApprovalAbove) return "amount";
  if (books.people.filter(mayApprove).length < 2) return null;
  const { addedBy } = proposal;
  if (addedBy && proposal.approvals.every((approval) => approval.by === addedBy)) {
    const { same, spread } = countedAlongside(books, proposal);
    const own = proposal.amount + sumBy(same, ({ amount }) => amount);
    if (own > dualApprovalAbove) return "own";
    if (own + sumBy(spread, ({ amount }) => amount) > dualApprovalAbove) return "spread";
  }
  const change = bankChangeOf(books, proposal);
  return change && (change.from || wasKnownBefore(books, proposal)) ? "bank" : null;
}

/**
 * Whether another bill's account was confirmed for this vendor and taken back. Undoing it must not make the next account look
 * like a first one, which a single person may confirm.
 */
const wasKnownBefore = (books: Pick<Books, "vendors">, proposal: Proposal): boolean =>
  findById(books.vendors, proposal.vendorId)?.bankChanges.some((change) => change.undone && change.proposalId !== proposal.id) ?? false;

function findDoubts(books: Books, proposal: Proposal, last: Bill | undefined): readonly Doubt[] {
  const usual = last && findAccount(books.accounts, last.account);
  const vendor = findById(books.vendors, proposal.vendorId);
  const [bill] = duplicateOf(books, proposal) ? [] : similarBills(books, proposal);
  const credits = similarCredits(books, proposal);
  const [credit] = credits.some((one) => sameNumber(one, proposal)) ? [] : credits;
  const [other] = similarProposals(books, proposal);
  const lookalike = !last && vendor && books.vendors.find((candidate) => candidate.id !== vendor.id && differInForm(candidate.name, vendor.name));
  return [
    ...(proposal.bankLast4 === "" && !isCredit(proposal) && !proposal.typed ? [{ kind: "no_account", onFile: vendor?.bankLast4 ?? "" } as const] : []),
    ...(bill ? [{ kind: "similar_bill", bill } as const] : []),
    ...(credit ? [{ kind: "similar_credit", credit } as const] : []),
    ...(other ? [{ kind: "similar_proposal", proposal: other } as const] : []),
    ...(lookalike ? [{ kind: "similar_vendor", vendor: lookalike } as const] : []),
    ...(proposal.split ? [{ kind: "split" } as const] : []),
    ...(usual?.retired ? [{ kind: "retired_account", name: usual.name } as const] : []),
    ...(proposal.typed ? [{ kind: "typed" } as const] : []),
  ];
}

function historyOf(count: number): string {
  if (count === 0) return "First bill from this vendor";
  const earlier = `earlier ${count === 1 ? "bill" : "bills"}`;
  return count < FAMILIAR_BILLS ? `Only ${count} ${earlier}` : count < RECENT_BILLS ? `${count} ${earlier}` : `The last ${count} bills`;
}

/**
 * How sure the ledger is, from facts it can check itself. What the agent says about its own confidence is not an
 * input: an agent must not be able to talk its way past the limit.
 */
function weighEvidence(books: Books, proposal: Proposal, prior: readonly Bill[]): readonly Signal[] {
  const usual = median(prior.map((bill) => bill.amount));
  const inRange = usual > 0 && Math.abs(proposal.amount - usual) <= usual * USUAL_RANGE;
  const last = prior[0];
  const documentTotal = sumBy(proposal.document.lines, (line) => line.amount);
  const order = proposal.purchaseOrder;
  const isRecurring = prior.length >= FAMILIAR_BILLS && inRange;

  const signals: readonly Signal[] = [
    {
      id: "history",
      label: "Regular vendor",
      detail: historyOf(prior.length),
      weight: 25,
      passed: prior.length >= FAMILIAR_BILLS,
    },
    {
      id: "amount",
      label: "Usual amount",
      detail: usual === 0 ? "Nothing to compare with" : `Usually about ${formatMoney(cents(Math.round(usual)))}`,
      weight: 25,
      passed: inRange,
    },
    {
      id: "account",
      label: "Usual account",
      detail: last?.split ? "Last split over several accounts" : last ? `Last charged to ${accountName(books.accounts, last.account)}` : "No earlier account",
      weight: 20,
      passed: last?.account === proposal.account && !last.split && !proposal.split,
    },
    {
      id: "expected",
      label: "Expected bill",
      detail: order
        ? order.amount === proposal.amount
          ? `Matches ${order.number}`
          : `${order.number} is for ${formatMoney(order.amount)}`
        : isRecurring
          ? "Recurring bill"
          : "No purchase order",
      weight: 15,
      passed: order ? order.amount === proposal.amount : isRecurring,
    },
    {
      id: "document",
      label: "Document adds up",
      detail: proposal.typed ? "Typed in, without a document" : `Lines total ${formatMoney(documentTotal)}`,
      weight: 15,
      passed: !proposal.typed && documentTotal === proposal.amount,
    },
  ];
  // What a credit comes to, and when, has nothing to do with the bills before it.
  return isCredit(proposal) ? signals.filter(({ id }) => id !== "amount" && id !== "expected") : signals;
}

export function findStops(books: Books, proposal: Proposal): readonly HardStop[] {
  const stops: HardStop[] = [];
  const duplicate = duplicateOf(books, proposal);
  if (duplicate) stops.push({ kind: "duplicate", bill: duplicate });
  const recorded = creditsLike(books, proposal).find((credit) => sameNumber(credit, proposal));
  if (recorded) stops.push({ kind: "duplicate_credit", credit: recorded });

  const bank = proposal.bankVerifiedBy ? null : bankChangeOf(books, proposal);
  if (bank) stops.push({ kind: "bank", onFile: bank.from, onBill: bank.to });
  if (!isPeriodOpen(books.periods, proposal.postingDate)) stops.push({ kind: "period" });
  return stops;
}

export function assess(books: Books, proposal: Proposal): Assessment {
  const { autoLimit, minConfidence } = books.policy;
  const prior = recentBills(books, proposal.vendorId).filter((bill) => isAnother(bill, proposal));
  const stops = findStops(books, proposal);
  const doubts = findDoubts(books, proposal, prior[0]);
  const signals = weighEvidence(books, proposal, prior);
  const secondPerson = whySecondPerson(books, proposal);
  const confidence = signals.reduce((total, signal) => total + (signal.passed ? signal.weight : 0), 0);
  const automatic = !isCredit(proposal) && confidence >= minConfidence && proposal.amount <= autoLimit && doubts.length === 0 && !secondPerson;
  return {
    tier: stops.length > 0 ? 3 : automatic ? 1 : 2,
    stops,
    doubts,
    signals,
    confidence,
    approvalsRequired: secondPerson ? 2 : 1,
    secondPerson,
  };
}
