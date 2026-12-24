import { accountOf } from "./accounts";
import { isPeriodOpen } from "./calendar";
import { type Bill, type Books, type Proposal, type ProposalTerms, findById } from "./books";
import { type JournalLine, credit, debit } from "./journal";
import { type Cents, cents, formatMoney, sumBy } from "./money";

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

const priorBills = (books: Books, proposal: Proposal): readonly Bill[] =>
  books.bills.filter((bill) => bill.vendorId === proposal.vendorId && !bill.voided && bill.proposalId !== proposal.id);

/**
 * How sure the ledger is, from facts it can check itself. What the agent says about its own confidence is not an
 * input: an agent must not be able to talk its way past the limit.
 */
export function weighEvidence(books: Books, proposal: Proposal): readonly Signal[] {
  const prior = priorBills(books, proposal);
  const usual = median(prior.map((bill) => bill.amount));
  const inRange = usual > 0 && Math.abs(proposal.amount - usual) <= usual * USUAL_RANGE;
  const usualAccount = prior.at(-1)?.account;
  const documentTotal = sumBy(proposal.document.lines, (line) => line.amount);
  const order = proposal.purchaseOrder;
  const isRecurring = prior.length >= FAMILIAR_BILLS && inRange;

  return [
    {
      id: "history",
      label: "Regular vendor",
      detail: prior.length === 0 ? "First bill from this vendor" : `${prior.length < FAMILIAR_BILLS ? "Only " : ""}${prior.length} earlier ${prior.length === 1 ? "bill" : "bills"}`,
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
  const number = proposal.billNumber.toLowerCase();
  const duplicate = priorBills(books, proposal).find((bill) => bill.number.toLowerCase() === number);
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
  const automatic = confidence >= minConfidence && proposal.amount <= autoLimit;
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
