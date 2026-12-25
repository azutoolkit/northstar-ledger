import type { AccountCode } from "@/ledger/accounts";
import type { MonthActivity } from "@/ledger/activity";
import type { Books, Slice } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import type { Command, Outcome } from "@/ledger/commands";
import type { History, HistoryPage } from "@/ledger/history";
import type { ListedDocument, OpeningBalances, OpeningState } from "@/ledger/opening";
import type { Cents } from "@/ledger/money";
import type { LedgerError } from "@/ledger/result";
import type { SpanTotals } from "@/ledger/statements";
import type { VendorDetails } from "@/ledger/vendor-accounts";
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

export interface InvoiceMail {
  readonly id: string;
  readonly email: string;
  readonly message?: string;
  readonly sentBy: string;
  readonly askedAt: string;
  /** Waiting until a mail server took it. Refused when none will. */
  readonly status: "WAITING" | "SENT" | "REFUSED";
}

/** How an invoice reached its customer. */
export interface Delivery {
  /** Whoever has it sees the invoice, without an account. */
  readonly link?: string;
  /** The newest first. */
  readonly mails: readonly InvoiceMail[];
  /** False for a sample company, whose customers are made up. */
  readonly canMail: boolean;
}

/** Work the server does in its own time. Its results arrive with the books. */
export interface WorkClient {
  /** `content` is the file in Base64. */
  addBill(request: Asked & { readonly name: string; readonly content: string }): Promise<void>;
  decideOnDocument(request: Asked & { readonly documentId: string; readonly what: "retry" | "dismiss" }): Promise<void>;
  /** `content` is the text of a CSV file. */
  importStatement(request: Asked & { readonly name: string; readonly content: string }): Promise<StatementImported>;
  opening(readerId: string): Promise<OpeningState>;
  postOpening(request: Asked & { readonly opening: OpeningBalances }): Promise<OpeningState>;
  takeBackOpening(request: Asked): Promise<OpeningState>;
  /** Reads a list of open invoices or unpaid bills from the text of a CSV file. Posts nothing. */
  readDocumentList(request: Asked & { readonly content: string }): Promise<readonly ListedDocument[]>;
  delivery(readerId: string, invoiceId: string): Promise<Delivery>;
  sendInvoice(request: Asked & { readonly invoiceId: string; readonly email: string; readonly message: string }): Promise<Delivery>;
  /** Makes a link. An earlier one stops working. */
  renewLink(request: Asked & { readonly invoiceId: string }): Promise<Delivery>;
  invoicePdf(readerId: string, invoiceId: string): Promise<Blob>;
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
