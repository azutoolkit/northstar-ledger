import type { TaxForm } from "./vendors";
import type { AccountCode, Chart } from "./accounts";
import type { DepositRequest } from "./deposit-requests";
import type { Deposit } from "./deposits";
import { type IsoDate, daysBetween } from "./calendar";
import type { BankLine, BillPayment, CardBatch, Sweep } from "./bank";
import type { Customer, Invoice } from "./invoices";
import type { Ledger } from "./journal";
import type { Letterhead } from "./letterhead";
import type { Movement, Payout } from "./payouts";
import { type Cents, ZERO, add, subtract } from "./money";
import type { PaymentRun, Way } from "./payment-runs";
import type { Charge } from "./splitting";
import type { RepeatingInvoice } from "./repeating";
import type { VendorAccount } from "./vendor-accounts";
import type { VendorCredit } from "./vendor-credits";

export interface Person {
  readonly id: string;
  readonly name: string;
  readonly role: string;
  readonly kind: "human" | "agent";
  /** What they may do. Agents have none, because they never decide. */
  readonly access?: "OWNER" | "BOOKKEEPER" | "VIEWER";
  readonly email?: string;
  /** Set when they can no longer get in. Their name stays on what they did. */
  readonly leftAt?: string;
}

export interface Vendor {
  readonly id: string;
  readonly name: string;
  /** Last digits of the bank account payments go to. Empty until a bill has named one. */
  readonly bankLast4: string;
  /** Every change of it that stands, the newest last. */
  readonly bankChanges: readonly BankChange[];
  /** From the day of a bill that does not say when it is due. */
  readonly termsDays?: number;
  readonly email?: string;
  readonly phone?: string;
  readonly address?: string;
  readonly taxForm?: TaxForm;
  /** As it stands on their W-9. */
  readonly legalName?: string;
  /** Whose tax number it is. The number itself stays on the server. */
  readonly taxNumberKind?: "BUSINESS" | "PERSON";
  readonly taxNumberLast4?: string;
}

export interface BankChange {
  /** A vendor's first account, taken back since. These come before the changes that stand. */
  readonly undone?: true;
  /** The digits before the change. */
  readonly from: string;
  /** The bill that asked for it. */
  readonly proposalId: string;
}

export interface Bill extends Charge {
  readonly id: string;
  readonly vendorId: string;
  readonly number: string;
  readonly billDate: IsoDate;
  readonly dueDate: IsoDate;
  readonly paid: Cents;
  /** What credits of the vendor cover. Missing for none. */
  readonly credited?: Cents;
  readonly voided: boolean;
  readonly entryId: string;
  readonly proposalId?: string;
  readonly revision: number;
  /** It came with the opening balances: its amount is what was left of it then. */
  readonly opening?: true;
}

/** The parts of a proposal a reviewer may correct. */
export interface ProposalTerms extends Charge {
  readonly postingDate: IsoDate;
  readonly dueDate: IsoDate;
}

export interface Decision {
  readonly by: string;
  readonly at: string;
}

export type ProposalStatus = "PENDING" | "APPROVED" | "REJECTED" | "AUTO_APPLIED";

export interface Proposal extends ProposalTerms {
  /** Set when the paper gives money back instead of asking for it. */
  readonly kind?: "CREDIT";
  readonly id: string;
  readonly vendorId: string;
  readonly billNumber: string;
  readonly billDate: IsoDate;
  readonly summary: string;
  readonly rationale: string;
  readonly receivedAt: string;
  readonly document: {
    readonly name: string;
    readonly lines: readonly { readonly description: string; readonly amount: Cents; readonly account?: AccountCode }[];
    /** Set when the original can be opened. */
    readonly fileId?: string;
  };
  /** Last digits of the bank account printed on the bill, or empty when it names none. */
  readonly bankLast4: string;
  /** Who brought the bill in, when a person did. */
  readonly addedBy?: string;
  /** A person typed it in, so there is no document to compare it with. */
  readonly typed?: true;
  readonly purchaseOrder?: { readonly number: string; readonly amount: Cents };
  readonly status: ProposalStatus;
  readonly approvals: readonly Decision[];
  readonly bankVerifiedBy?: string;
  readonly rejection?: Decision & { readonly reason: string };
  readonly decidedAt?: string;
  readonly billId?: string;
  /** What it became, instead of a bill. */
  readonly creditId?: string;
  /** Goes up with every change. A decision names the one it was made on, so nobody approves what they did not see. */
  readonly revision: number;
}

export interface PolicySettings {
  readonly autoLimit: Cents;
  readonly minConfidence: number;
  readonly dualApprovalAbove: Cents;
  /** Sales tax in hundredths of a percent: 800 is 8%. */
  readonly salesTaxBps: number;
  /** What may happen without a person. */
  readonly autoPost: boolean;
  readonly autoMatch: boolean;
  readonly sendReminders: boolean;
}

/** A bill that came in and is not a proposal yet. */
export interface IncomingDocument {
  readonly id: string;
  readonly name: string;
  readonly status: "RECEIVED" | "PROPOSED" | "FAILED" | "DISMISSED";
  readonly problem?: string;
  readonly proposalId?: string;
  readonly addedBy: string;
  readonly addedAt: string;
}

/** What keeps entries from the accounting software, and only a person can change. */
export interface ExportTrouble {
  readonly service: "quickbooks" | "xero" | "netsuite";
  readonly refused: number;
  /** Entries that wait because one of their accounts has no counterpart there. */
  readonly unmatched?: number;
  readonly broken: boolean;
  /** When its certificate ends, if that is soon. */
  readonly endsOn?: IsoDate;
}

/** What Plaid says that it holds for this company. Payments only leave from what is there. */
export interface PlaidMoney {
  readonly available: Cents;
  /** On its way there from the bank. */
  readonly arriving: Cents;
  readonly checkedAt: string;
  /** What Plaid has more than the books say, and has had for a while. */
  readonly difference?: Cents;
}

/**
 * What the ledger knows. Commands take one and answer with the next. The lists in `Slice` grow for ever, so the books may
 * hold only the part that matters now (`working-set.ts`); everything else is always whole.
 */
export interface Books extends Ledger {
  readonly company: string;
  /** By number. */
  readonly accounts: Chart;
  readonly people: readonly Person[];
  readonly vendors: readonly Vendor[];
  /** Where they are paid: those in use, and those that wait for somebody to confirm them. */
  readonly vendorAccounts: readonly VendorAccount[];
  readonly policy: PolicySettings;
  readonly letterhead: Letterhead;
  readonly bills: readonly Bill[];
  readonly proposals: readonly Proposal[];
  readonly vendorCredits: readonly VendorCredit[];
  readonly customers: readonly Customer[];
  readonly deposits: readonly Deposit[];
  readonly depositRequests: readonly DepositRequest[];
  /** The number of the last one, or 0. */
  readonly lastRequest: number;
  /** With those that were stopped. */
  readonly repeating: readonly RepeatingInvoice[];
  readonly invoices: readonly Invoice[];
  /** The number of the invoice finalized last, or 0. */
  readonly lastInvoice: number;
  /** What the bank account holds, with every line that came in. */
  readonly bankBalance: Cents;
  readonly bankLines: readonly BankLine[];
  readonly cardBatches: readonly CardBatch[];
  readonly billPayments: readonly BillPayment[];
  readonly sweeps: readonly Sweep[];
  /** How vendors can be paid from here. */
  readonly ways: readonly Way[];
  /** Those that are open, and what was sent lately. */
  readonly paymentRuns: readonly PaymentRun[];
  /** The number of the last one, or 0. */
  readonly lastRun: number;
  readonly payouts: readonly Payout[];
  readonly movements: readonly Movement[];
  readonly documents: readonly IncomingDocument[];
  /** Missing until this company pays through Plaid. */
  readonly plaid?: PlaidMoney;
  /** New bank lines are being compared with the books. */
  readonly matching?: boolean;
  /** Missing while all is well with the accounting software, or without one. */
  readonly exportTrouble?: ExportTrouble;
}

/** The lists that grow with every day of business. */
export const GROWING = ["journal", "bills", "proposals", "invoices", "bankLines", "cardBatches", "billPayments", "sweeps", "payouts", "movements", "vendorCredits", "deposits", "depositRequests"] as const;
export type Slice = Pick<Books, (typeof GROWING)[number]>;

export type BillStatus = "Open" | "Partly paid" | "Overdue" | "Paid" | "Void";

export const amountDue = (bill: Bill): Cents => (bill.voided ? ZERO : subtract(bill.amount, add(bill.paid, bill.credited ?? ZERO)));

export function billStatus(bill: Bill, today: IsoDate): BillStatus {
  if (bill.voided) return "Void";
  if (amountDue(bill) === 0) return "Paid";
  if (daysBetween(bill.dueDate, today) > 0) return "Overdue";
  return amountDue(bill) < bill.amount ? "Partly paid" : "Open";
}

export const isCredit = ({ kind }: Pick<Proposal, "kind">): boolean => kind === "CREDIT";

export const findById = <T extends { readonly id: string }>(items: readonly T[], id: string): T | undefined =>
  items.find((item) => item.id === id);

/** Whether the person may decide on bills. Whoever has left may not. */
export const mayApprove = ({ access, leftAt }: Person): boolean => !leftAt && (access === "OWNER" || access === "BOOKKEEPER");

export const vendorName = (books: Books, id: string): string => findById(books.vendors, id)?.name ?? "Unknown vendor";
export const customerName = (books: Pick<Books, "customers">, id: string): string => findById(books.customers, id)?.name ?? "Unknown customer";
export const personName = (books: Books, id: string): string => findById(books.people, id)?.name ?? "Unknown";
