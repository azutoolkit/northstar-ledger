import type { Aging, AgingSide } from "@/ledger/aging";
import type { CustomerStatement } from "@/ledger/customer-statement";
import type { AccountCode } from "@/ledger/accounts";
import type { MonthActivity } from "@/ledger/activity";
import type { Books, Slice } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import type { Command, Outcome } from "@/ledger/commands";
import type { History, HistoryPage } from "@/ledger/history";
import type { InvoiceItem } from "@/ledger/invoices";
import type { ListedDocument, OpeningBalances, OpeningState } from "@/ledger/opening";
import type { Cents } from "@/ledger/money";
import type { LedgerError } from "@/ledger/result";
import type { SpanTotals } from "@/ledger/statements";
import type { VendorDetails } from "@/ledger/vendor-accounts";
import type { VendorPayment, VendorTotals } from "@/ledger/vendor-tax";
import type { Ref } from "@/ledger/working-set";

/** The ledger looked at the request and said no. Trying again unchanged gives the same answer. */
export class Refused extends Error {
  override readonly name = "Refused";
  constructor(readonly reason: LedgerError) {
    super(reason.message);
  }
}

/** The request may not have arrived. Sending it again with the same key is safe. */
export class Unreachable extends Error {
  override readonly name = "Unreachable";
  constructor() {
    super("The ledger could not be reached.");
  }
}

export interface Request {
  readonly key: string;
  readonly actorId: string;
  readonly command: Command;
  /** From an authenticator app. It is not part of the command, because a command is remembered. */
  readonly code?: string;
}

interface Asked {
  readonly key: string;
  readonly actorId: string;
}

export interface StatementImported {
  readonly added: number;
  /** Lines the books had already. */
  readonly known: number;
}

/** Whose account, from one day to another. */
export interface StatementOf {
  readonly customerId: string;
  readonly from: IsoDate;
  readonly to: IsoDate;
}

/** What can go to a customer: an invoice or a deposit request. */
export interface SentDocument {
  readonly kind: "invoice" | "request";
  readonly id: string;
}

export interface CustomerMail {
  readonly id: string;
  readonly email: string;
  readonly message?: string;
  readonly sentBy: string;
  readonly askedAt: string;
  /** Waiting until a mail server took it. Refused when none will. */
  readonly status: "WAITING" | "SENT" | "REFUSED";
}

/** How it reached its customer. */
export interface Delivery {
  /** Whoever has it sees it, without an account. */
  readonly link?: string;
  /** The newest first. */
  readonly mails: readonly CustomerMail[];
  /** False for a sample company, whose customers are made up. */
  readonly canMail: boolean;
}

/** A contract, a quote, an order or an invoice this company sent, as the file it came in. */
export interface SalesDocument {
  readonly id: string;
  readonly name: string;
  readonly status: "RECEIVED" | "READY" | "FAILED" | "DONE";
  readonly problem?: string;
  /** How many payments were found in it. */
  readonly listed: number;
  readonly addedBy: string;
  readonly addedAt: string;
  /** Which of them are on an invoice, by their place in the list. */
  readonly billed: readonly { readonly payment: number; readonly invoiceId: string }[];
}

export interface SalesDocuments {
  /** False while nobody could read a file. */
  readonly canRead: boolean;
  readonly documents: readonly SalesDocument[];
}

export interface SalesPayment {
  readonly label: string;
  /** Missing when the file does not say. */
  readonly issueDate?: IsoDate;
  readonly dueDate?: IsoDate;
  readonly items: readonly InvoiceItem[];
  readonly note?: string;
}

/** What a file says, beside what the books know. All of it is a claim by whoever wrote the file. */
export interface SalesDocumentRead {
  readonly document: SalesDocument;
  readonly facts: {
    readonly kind: "contract" | "quote" | "order" | "invoice";
    readonly number?: string;
    readonly seller: string;
    readonly buyer: { readonly name: string; readonly email?: string; readonly address?: string };
    readonly summary: string;
    readonly payments: readonly SalesPayment[];
  };
  /** The customer the books know the buyer as. */
  readonly customerId?: string;
  /** What a person should look at first. */
  readonly concerns: readonly string[];
}

/** A bill without a document. Its amount is what the lines come to. */
export interface TypedBill {
  /** A vendor of these books, or the name of a new one. */
  readonly vendor: { readonly id: string } | { readonly name: string };
  readonly number: string;
  readonly billDate: IsoDate;
  /** Left out, it follows from the vendor's days to pay. */
  readonly dueDate?: IsoDate;
  readonly lines: readonly { readonly description: string; readonly amount: Cents; readonly account: AccountCode }[];
}

/** Work the server does in its own time. Its results arrive with the books. */
export interface WorkClient {
  /** `content` is the file in Base64. */
  addBill(request: Asked & { readonly name: string; readonly content: string }): Promise<void>;
  /** `mark` tells one typed bill from the next, however alike they are. */
  typeBill(request: Asked & { readonly mark: string; readonly bill: TypedBill }): Promise<void>;
  decideOnDocument(request: Asked & { readonly documentId: string; readonly what: "retry" | "dismiss" }): Promise<void>;
  salesDocuments(readerId: string): Promise<SalesDocuments>;
  salesDocument(readerId: string, documentId: string): Promise<SalesDocumentRead>;
  /** `content` is the file in Base64. The same file again is the one that is there already. */
  addSalesDocument(request: Asked & { readonly name: string; readonly content: string }): Promise<SalesDocument>;
  decideOnSalesDocument(request: Asked & { readonly documentId: string; readonly what: "retry" | "dismiss" }): Promise<void>;
  /** Makes a draft of each of these payments, or none at all. */
  billSalesDocument(request: Asked & { readonly documentId: string; readonly customerId: string; readonly payments: readonly number[] }): Promise<void>;
  /** `content` is the text of a CSV file. */
  importStatement(request: Asked & { readonly name: string; readonly content: string }): Promise<StatementImported>;
  opening(readerId: string): Promise<OpeningState>;
  postOpening(request: Asked & { readonly opening: OpeningBalances }): Promise<OpeningState>;
  takeBackOpening(request: Asked): Promise<OpeningState>;
  /** Reads a list of open invoices or unpaid bills from the text of a CSV file. Posts nothing. */
  readDocumentList(request: Asked & { readonly content: string }): Promise<readonly ListedDocument[]>;
  delivery(readerId: string, document: SentDocument): Promise<Delivery>;
  sendDocument(request: Asked & { readonly document: SentDocument; readonly email: string; readonly message: string }): Promise<Delivery>;
  /** Makes a link. An earlier one stops working. */
  renewLink(request: Asked & { readonly document: SentDocument }): Promise<Delivery>;
  documentPdf(readerId: string, document: SentDocument): Promise<Blob>;
  /** How statements reached a customer. They have no link. */
  statementDelivery(readerId: string, customerId: string): Promise<Delivery>;
  sendStatement(request: Asked & StatementOf & { readonly email: string; readonly message: string }): Promise<Delivery>;
  statementPdf(readerId: string, statement: StatementOf): Promise<Blob>;
  /** Says what a difference between Plaid and the books was. */
  explainPlaid(request: Asked & { readonly amount: Cents; readonly account: AccountCode }): Promise<void>;
  /** Writes down where a vendor wants to be paid. The numbers are never sent back. */
  enterAccount(request: Asked & { readonly vendorId: string; readonly details: VendorDetails }): Promise<void>;
  /** `number` is what the vendor said on the telephone. */
  confirmAccount(request: Asked & { readonly vendorId: string; readonly accountId: string; readonly routing: string; readonly number: string }): Promise<void>;
  removeAccount(request: Asked & { readonly vendorId: string; readonly accountId: string }): Promise<void>;
}

/** Everything the interface needs from whoever keeps the books. */
export interface LedgerClient {
  /** Missing when nobody is there to do it. */
  readonly work?: WorkClient;
  /** The part of the books that matters now, as this person may see it. */
  load(readerId: string): Promise<Books>;
  /** What came before: the rows after a place in a list, and all their drawers show. */
  page(readerId: string, history: History, after?: string): Promise<HistoryPage>;
  /** One document with all its drawer shows. Empty when there is none. */
  open(readerId: string, ref: Ref): Promise<Slice>;
  /** What went through the revenue and expense accounts, month by month. */
  activity(readerId: string): Promise<readonly MonthActivity[]>;
  /** What went through every account in a span of days, for the statements. */
  totals(readerId: string, from: IsoDate, to: IsoDate): Promise<SpanTotals>;
  /** Who owed what on a day. */
  aging(readerId: string, side: AgingSide, on: IsoDate): Promise<Aging>;
  /** What one customer was billed, paid and still owed. */
  customerStatement(readerId: string, statement: StatementOf): Promise<CustomerStatement>;
  /** What went to each vendor in a year, by the day of the payment. */
  vendorTotals(readerId: string, year: number): Promise<VendorTotals>;
  /** The payments behind the total of one of them. */
  vendorPayments(readerId: string, vendorId: string, year: number): Promise<readonly VendorPayment[]>;
  /** Every line of the journal in a span of days, as the text of a CSV file. */
  journalFile(readerId: string, from: IsoDate, to: IsoDate): Promise<string>;
  /** What somebody brings to the bank for a released payment. */
  paymentFile(readerId: string, runId: string): Promise<string>;
  /** The newest few of everything that mentions a text. */
  search(readerId: string, text: string): Promise<Slice>;
  execute(request: Request): Promise<Outcome>;
}

/** A client whose books are made up, so they can be thrown away. */
export interface SampleClient extends LedgerClient {
  /** The next `load` finds the company as it started. */
  reset(): Promise<void>;
}
