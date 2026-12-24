import { accountOf } from "./accounts";
import { isPeriodOpen } from "./calendar";
import { type Bill, type Books, type Proposal, type ProposalTerms, findById } from "./books";
import { type JournalLine, credit, debit } from "./journal";
import { type Cents, cents, formatMoney, sumBy } from "./money";
import { newestFirst, placeOfBill } from "./order";

export interface Signal {
  readonly id: "history" | "amount" | "account" | "expected" | "document";
  readonly label: string;
  readonly detail: string;
  readonly weight: number;
  readonly passed: boolean;
}

export type HardStop =
  | { readonly kind: "duplicate"; readonly bill: Bill }
  | { readonly kind: "bank"; readonly onFile: string; readonly onBill: string }
  | { readonly kind: "period" };

/** 1: posts by itself. 2: a person decides. 3: stopped until something is resolved. */
export type Tier = 1 | 2 | 3;

export interface Assessment {
  readonly tier: Tier;
  readonly stops: readonly HardStop[];
  readonly signals: readonly Signal[];
  readonly confidence: number;
  readonly approvalsRequired: 1 | 2;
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
  const number = proposal.billNumber.toLowerCase();
  return billsOf(books, proposal.vendorId).find((bill) => bill.number.toLowerCase() === number && isAnother(bill, proposal));
};

function historyOf(count: number): string {
  if (count === 0) return "First bill from this vendor";
  const earlier = `earlier ${count === 1 ? "bill" : "bills"}`;
  return count < FAMILIAR_BILLS ? `Only ${count} ${earlier}` : count < RECENT_BILLS ? `${count} ${earlier}` : `The last ${count} bills`;
}

/**
 * How sure the ledger is, from facts it can check itself. What the agent says about its own confidence is not an
 * input: an agent must not be able to talk its way past the limit.
 */
export function weighEvidence(books: Books, proposal: Proposal): readonly Signal[] {
  const prior = recentBills(books, proposal.vendorId).filter((bill) => isAnother(bill, proposal));
  const usual = median(prior.map((bill) => bill.amount));
  const inRange = usual > 0 && Math.abs(proposal.amount - usual) <= usual * USUAL_RANGE;
  const usualAccount = prior[0]?.account;
  const documentTotal = sumBy(proposal.document.lines, (line) => line.amount);
  const order = proposal.purchaseOrder;
  const isRecurring = prior.length >= FAMILIAR_BILLS && inRange;

  return [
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
      detail: usualAccount ? `Last charged to ${accountOf(usualAccount).name}` : "No earlier account",
      weight: 20,
      passed: usualAccount === proposal.account,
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
      detail: `Lines total ${formatMoney(documentTotal)}`,
      weight: 15,
      passed: documentTotal === proposal.amount,
    },
  ];
}

export function findStops(books: Books, proposal: Proposal): readonly HardStop[] {
  const stops: HardStop[] = [];
  const duplicate = duplicateOf(books, proposal);
  if (duplicate) stops.push({ kind: "duplicate", bill: duplicate });

  const onFile = findById(books.vendors, proposal.vendorId)?.bankLast4;
  if (onFile !== undefined && onFile !== proposal.bankLast4 && !proposal.bankVerifiedBy) {
    stops.push({ kind: "bank", onFile, onBill: proposal.bankLast4 });
  }
  if (!isPeriodOpen(books.periods, proposal.postingDate)) stops.push({ kind: "period" });
  return stops;
}

export function assess(books: Books, proposal: Proposal): Assessment {
  const { autoLimit, minConfidence, dualApprovalAbove } = books.policy;
  const stops = findStops(books, proposal);
  const signals = weighEvidence(books, proposal);
  const confidence = signals.reduce((total, signal) => total + (signal.passed ? signal.weight : 0), 0);
  const automatic = confidence >= minConfidence && proposal.amount <= Math.min(autoLimit, dualApprovalAbove);
  return {
    tier: stops.length > 0 ? 3 : automatic ? 1 : 2,
    stops,
    signals,
    confidence,
    approvalsRequired: proposal.amount > dualApprovalAbove ? 2 : 1,
  };
}

/** The entry approving these terms would post. The preview and the posting both use this. */
export const billLines = ({ account, amount }: Pick<ProposalTerms, "account" | "amount">): readonly JournalLine[] => [
  debit(account, amount),
  credit("2010", amount),
];
