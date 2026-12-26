import type { Aging, AgingSide } from "@/ledger/aging";
import type { CustomerStatement } from "@/ledger/customer-statement";
import type { MonthActivity } from "@/ledger/activity";
import type { Books, Slice } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import type { Command, Outcome } from "@/ledger/commands";
import type { History, HistoryPage } from "@/ledger/history";
import type { ListedDocument, OpeningState } from "@/ledger/opening";
import { sumBy } from "@/ledger/money";
import type { LedgerErrorCode } from "@/ledger/result";
import type { SpanTotals } from "@/ledger/statements";
import type { VendorPayment, VendorTotals } from "@/ledger/vendor-tax";
import { EMPTY, type Ref } from "@/ledger/working-set";
import { OURS, SignedOut, errorIn } from "./server";
import { type Delivery, type LedgerClient, Refused, type Request, type SalesDocument, type SalesDocumentRead, type SalesDocuments, type SentDocument, type StatementImported, type StatementOf, Unreachable, type WorkClient } from "./client";

export interface Call {
  readonly method: "POST" | "PUT" | "DELETE";
  readonly path: string;
  readonly body: object;
}

const segment = encodeURIComponent;

/** Where each command goes on the server. */
export function callFor(command: Command): Call {
  switch (command.type) {
    case "approve": {
      const { terms, bankVerified, revision } = command;
      return { method: "POST", path: `/v1/proposals/${segment(command.proposalId)}/approve`, body: { revision, terms: terms && termsOf(terms), bankVerified } };
    }
    case "reject":
      return { method: "POST", path: `/v1/proposals/${segment(command.proposalId)}/reject`, body: { revision: command.revision, reason: command.reason } };
    case "undo":
      return { method: "POST", path: `/v1/proposals/${segment(command.proposalId)}/undo`, body: { revision: command.revision } };
    case "reverse":
      return { method: "POST", path: `/v1/entries/${segment(command.entryId)}/reverse`, body: {} };
    case "match_bank_line":
      return { method: "POST", path: `/v1/bank-lines/${segment(command.lineId)}/match`, body: { revision: command.revision, how: command.match } };
    case "unmatch_bank_line":
      return { method: "POST", path: `/v1/bank-lines/${segment(command.lineId)}/unmatch`, body: { revision: command.revision } };
    case "lock_month":
      return { method: "POST", path: `/v1/periods/${segment(command.start)}/lock`, body: {} };
    case "change_policy":
      return { method: "PUT", path: "/v1/policy", body: command.changes };
    case "add_account":
      return { method: "POST", path: "/v1/accounts", body: { code: command.code, name: command.name, ...(command.purpose ? { purpose: command.purpose } : {}) } };
    case "change_account":
      return { method: "PUT", path: `/v1/accounts/${segment(command.code)}`, body: { ...(command.name === undefined ? {} : { name: command.name }), ...(command.retired === undefined ? {} : { retired: command.retired }) } };
    case "remove_account":
      return { method: "DELETE", path: `/v1/accounts/${segment(command.code)}`, body: {} };
    case "add_customer":
      return { method: "POST", path: "/v1/customers", body: command.customer };
    case "change_customer":
      return { method: "PUT", path: `/v1/customers/${segment(command.customerId)}`, body: { termsDays: command.termsDays, ...(command.email ? { email: command.email } : {}), ...(command.address ? { address: command.address } : {}) } };
    case "change_letterhead":
      return { method: "PUT", path: "/v1/letterhead", body: command.changes };
    case "change_logo":
      return { method: "PUT", path: "/v1/logo", body: { logo: command.logo } };
    case "post_movement":
      return { method: "POST", path: `/v1/movements/${segment(command.movementId)}/post`, body: { revision: command.revision, how: command.how } };
    case "reopen_movement":
      return { method: "POST", path: `/v1/movements/${segment(command.movementId)}/reopen`, body: { revision: command.revision } };
    case "record_bill_payment":
      return { method: "POST", path: `/v1/bills/${segment(command.billId)}/payments`, body: { revision: command.revision, amount: command.amount, on: command.on } };
    case "reverse_bill_payment":
      return { method: "POST", path: `/v1/bills/${segment(command.billId)}/payments/${segment(command.paymentId)}/reverse`, body: { revision: command.revision } };
    case "add_vendor":
      return { method: "POST", path: "/v1/vendors", body: command.vendor };
    case "change_vendor": {
      const { type: _type, vendorId, ...contact } = command;
      return { method: "PUT", path: `/v1/vendors/${segment(vendorId)}`, body: contact };
    }
    case "change_vendor_tax": {
      const { type: _type, vendorId, ...tax } = command;
      return { method: "PUT", path: `/v1/vendors/${segment(vendorId)}/tax`, body: tax };
    }
    case "mark_card_payment":
      return { method: "PUT", path: `/v1/bills/${segment(command.billId)}/payments/${segment(command.paymentId)}/card`, body: { byCard: command.byCard } };
    case "save_repeating":
      return { method: "PUT", path: `/v1/repeating-invoices/${segment(command.repeatingId)}`, body: { revision: command.revision, terms: command.terms } };
    case "pause_repeating":
      return { method: "POST", path: `/v1/repeating-invoices/${segment(command.repeatingId)}/pause`, body: { revision: command.revision } };
    case "resume_repeating":
      return { method: "POST", path: `/v1/repeating-invoices/${segment(command.repeatingId)}/resume`, body: { revision: command.revision } };
    case "stop_repeating":
      return { method: "POST", path: `/v1/repeating-invoices/${segment(command.repeatingId)}/stop`, body: { revision: command.revision } };
    case "request_deposit":
      return { method: "PUT", path: `/v1/deposit-requests/${segment(command.requestId)}`, body: { customerId: command.customerId, amount: command.amount, description: command.description, dueDate: command.dueDate } };
    case "withdraw_deposit_request":
      return { method: "POST", path: `/v1/deposit-requests/${segment(command.requestId)}/withdraw`, body: { revision: command.revision } };
    case "use_deposit":
      return { method: "POST", path: `/v1/deposits/${segment(command.depositId)}/uses`, body: { revision: command.revision, invoiceId: command.invoiceId, amount: command.amount } };
    case "take_back_deposit_use":
      return { method: "POST", path: `/v1/deposits/${segment(command.depositId)}/uses/${segment(command.useId)}/take-back`, body: { revision: command.revision } };
    case "record_vendor_credit": {
      const { creditId: id, vendorId, number, on, amount, account, reason } = command;
      return { method: "POST", path: "/v1/vendor-credits", body: { id, vendorId, number, on, amount, account, reason } };
    }
    case "use_vendor_credit":
      return { method: "POST", path: `/v1/vendor-credits/${segment(command.creditId)}/uses`, body: { revision: command.revision, billId: command.billId, amount: command.amount } };
    case "take_back_credit_use":
      return { method: "POST", path: `/v1/vendor-credits/${segment(command.creditId)}/uses/${segment(command.useId)}/take-back`, body: { revision: command.revision } };
    case "prepare_payments":
      return { method: "POST", path: "/v1/payment-runs", body: { id: command.runId, way: command.way, payments: command.payments } };
    case "release_payments":
      return { method: "POST", path: `/v1/payment-runs/${segment(command.runId)}/release`, body: { revision: command.revision } };
    case "cancel_payments":
      return { method: "POST", path: `/v1/payment-runs/${segment(command.runId)}/cancel`, body: { revision: command.revision } };
    case "confirm_file":
      return { method: "POST", path: `/v1/payment-runs/${segment(command.runId)}/confirm`, body: { revision: command.revision, on: command.on } };
    default:
      return invoiceCall(command);
  }
}

/** Callers may pass a whole proposal as its own terms. Only what can be corrected is sent. */
const termsOf = ({ amount, account, split, postingDate, dueDate }: NonNullable<Extract<Command, { type: "approve" }>["terms"]>) => ({
  amount,
  account,
  ...(split ? { split } : {}),
  postingDate,
  dueDate,
});

type InvoiceCommand = Exclude<Extract<Command, { readonly invoiceId: string }>, { readonly depositId: string }>;

function invoiceCall(command: InvoiceCommand): Call {
  const path = `/v1/invoices/${segment(command.invoiceId)}`;
  const { revision } = command;
  switch (command.type) {
    case "save_invoice":
      return { method: "PUT", path, body: { revision, terms: command.terms } };
    case "finalize_invoice":
      return { method: "POST", path: `${path}/finalize`, body: { revision, terms: command.terms } };
    case "record_payment":
      return { method: "POST", path: `${path}/payments`, body: { revision, amount: command.amount, on: command.on } };
    case "reverse_payment":
      return { method: "POST", path: `${path}/payments/${segment(command.paymentId)}/reverse`, body: { revision } };
    case "credit_invoice":
      return { method: "POST", path: `${path}/credits`, body: { revision, amount: command.amount, reason: command.reason } };
    case "void_invoice":
      return { method: "POST", path: `${path}/void`, body: { revision } };
    case "write_off_invoice":
      return { method: "POST", path: `${path}/write-off`, body: { revision } };
  }
}

const accountOf = ({ customerId, from, to }: StatementOf, part = ""): string => `/v1/customers/${segment(customerId)}/statement${part}?${new URLSearchParams({ from, to })}`;
const placeOf = ({ kind, id }: SentDocument): string => `/v1/${kind === "invoice" ? "invoices" : "deposit-requests"}/${segment(id)}`;

const PATHS = { journal: "entries", bills: "bills", invoices: "invoices", bankLines: "bank-lines", proposals: "proposals", vendorCredits: "vendor-credits", deposits: "deposits", depositRequests: "deposit-requests" } as const satisfies Record<Ref["list"], string>;

export const pathTo = ({ list, id }: Ref): string => `/v1/${PATHS[list]}/${segment(id)}`;

export function pathOf(history: History, after?: string): string {
  const query = new URLSearchParams({
    ...(history.list === "entries" && history.account ? { account: history.account } : {}),
    ...(history.list === "bills" ? { show: history.show } : {}),
    ...("vendorId" in history && history.vendorId !== undefined ? { vendor: history.vendorId } : {}),
    ...("customerId" in history && history.customerId !== undefined ? { customer: history.customerId } : {}),
    ...(after === undefined ? {} : { after }),
  });
  const path = `/v1/${history.list === "entries" ? "entries" : PATHS[history.list]}`;
  return query.size > 0 ? `${path}?${query}` : path;
}

const CODES = {
  not_found: true,
  already_decided: true,
  already_posted: true,
  stale: true,
  unbalanced: true,
  invalid_line: true,
  invalid_input: true,
  period_closed: true,
  duplicate_bill: true,
  bank_unverified: true,
  same_approver: true,
  not_reversible: true,
  overpaid: true,
  wrong_state: true,
  not_allowed: true,
  books_disagree: true,
} as const satisfies Record<LedgerErrorCode, true>;

/** What only the server can refuse, in words meant for people. */
const SERVER_CODES = new Set(["not_a_bill", "not_a_contract", "too_large", "reading_not_set_up", "not_a_statement", "not_a_list", "too_many_attempts", "wrong_number", "code_required", "wrong_code"]);
const ABOUT_CODES = new Set(["code_required", "wrong_code"]);

const isCode = (code: unknown): code is LedgerErrorCode => typeof code === "string" && Object.hasOwn(CODES, code);

/** Anything the interface does not know is a refusal it cannot explain. */
async function refusalIn(response: Response): Promise<Refused> {
  const { code, message } = await errorIn(response);
  return new Refused({
    code: isCode(code) ? code : "invalid_input",
    message: (isCode(code) || SERVER_CODES.has(code)) && message ? message : "The ledger did not accept this.",
  });
}

export interface HttpOptions {
  readonly fetch: typeof fetch;
  /** False makes every request fail, to see how the interface recovers. */
  readonly reachable: () => boolean;
  /** The session ended, or belongs to somebody else by now. */
  readonly onSignedOut: () => void;
}

const LONGEST_SUMMARY = 200;
const shortened = (text: string): string => (text.length > LONGEST_SUMMARY ? `${text.slice(0, LONGEST_SUMMARY - 1)}…` : text);

/** Keeps the books on the server. */
export class HttpLedgerClient implements LedgerClient {
  readonly work: WorkClient = {
    addBill: async ({ key, actorId, name, content }) => void (await this.command(actorId, key, "POST", "/v1/documents", { name, content })),
    typeBill: async ({ key, actorId, mark, bill: { vendor, lines, ...bill } }) => {
      const facts = {
        ...bill, lines, typed: mark, amount: sumBy(lines, ({ amount }) => amount), summary: shortened(lines.map(({ description }) => description).join(", ")),
        // The server goes by the id, and wants a name in any case.
        ...("id" in vendor ? { vendor: vendor.id, vendorId: vendor.id } : { vendor: vendor.name }),
      };
      await this.command(actorId, key, "POST", "/v1/documents", { name: "Typed in", bill: facts });
    },
    decideOnDocument: async ({ key, actorId, documentId, what }) => void (await this.command(actorId, key, "POST", `/v1/documents/${segment(documentId)}/${what}`, {})),
    salesDocuments: async (readerId) => (await this.read(readerId, "/v1/sales-documents")) as SalesDocuments,
    salesDocument: async (readerId, documentId) => (await this.read(readerId, `/v1/sales-documents/${segment(documentId)}`)) as SalesDocumentRead,
    addSalesDocument: async ({ key, actorId, name, content }) =>
      ((await (await this.command(actorId, key, "POST", "/v1/sales-documents", { name, content })).json()) as { readonly document: SalesDocument }).document,
    decideOnSalesDocument: async ({ key, actorId, documentId, what }) =>
      void (await this.command(actorId, key, "POST", `/v1/sales-documents/${segment(documentId)}/${what}`, {})),
    billSalesDocument: async ({ key, actorId, documentId, customerId, payments }) =>
      void (await this.command(actorId, key, "POST", `/v1/sales-documents/${segment(documentId)}/bill`, { customerId, payments })),
    importStatement: async ({ key, actorId, name, content }) =>
      (await (await this.command(actorId, key, "POST", "/v1/bank-lines/import", { name, content })).json()) as StatementImported,
    opening: async (readerId) => (await this.read(readerId, "/v1/opening")) as OpeningState,
    postOpening: async ({ key, actorId, opening }) => (await (await this.command(actorId, key, "POST", "/v1/opening", { opening })).json()) as OpeningState,
    takeBackOpening: async ({ key, actorId }) => (await (await this.command(actorId, key, "POST", "/v1/opening/take-back", {})).json()) as OpeningState,
    readDocumentList: async ({ key, actorId, content }) =>
      (await (await this.command(actorId, key, "POST", "/v1/opening/list", { content })).json()) as readonly ListedDocument[],
    delivery: async (readerId, document) => (await this.read(readerId, `${placeOf(document)}/delivery`)) as Delivery,
    sendDocument: async ({ key, actorId, document, email, message }) =>
      (await (await this.command(actorId, key, "POST", `${placeOf(document)}/send`, { email, message })).json()) as Delivery,
    renewLink: async ({ key, actorId, document }) => (await (await this.command(actorId, key, "POST", `${placeOf(document)}/link`, {})).json()) as Delivery,
    documentPdf: (readerId, document) => this.pdf(readerId, `${placeOf(document)}/pdf`),
    statementDelivery: async (readerId, customerId) => (await this.read(readerId, `/v1/customers/${segment(customerId)}/statement/delivery`)) as Delivery,
    sendStatement: async ({ key, actorId, customerId, from, to, email, message }) =>
      (await (await this.command(actorId, key, "POST", `/v1/customers/${segment(customerId)}/statement/send`, { from, to, email, message })).json()) as Delivery,
    statementPdf: (readerId, statement) => this.pdf(readerId, accountOf(statement, "/pdf")),
    explainPlaid: async ({ key, actorId, amount, account }) => void (await this.command(actorId, key, "POST", "/v1/plaid-money/explain", { amount, account })),
    enterAccount: async ({ key, actorId, vendorId, details }) => void (await this.command(actorId, key, "POST", `/v1/vendors/${segment(vendorId)}/account`, details)),
    confirmAccount: async ({ key, actorId, vendorId, accountId, routing, number }) =>
      void (await this.command(actorId, key, "POST", `/v1/vendors/${segment(vendorId)}/account/confirm`, { accountId, routing, number })),
    removeAccount: async ({ key, actorId, vendorId, accountId }) =>
      void (await this.command(actorId, key, "DELETE", `/v1/vendors/${segment(vendorId)}/account/${segment(accountId)}`, {})),
  };

  constructor(private readonly options: HttpOptions) {}

  /** Everybody in a company sees the same books. */
  async load(readerId: string): Promise<Books> {
    return (await this.read(readerId, "/v1/books")) as Books;
  }

  async page(readerId: string, history: History, after?: string): Promise<HistoryPage> {
    return (await this.read(readerId, pathOf(history, after))) as HistoryPage;
  }

  async open(readerId: string, ref: Ref): Promise<Slice> {
    return this.read(readerId, pathTo(ref)).then(
      (slice) => slice as Slice,
      (error: unknown) => {
        if (error instanceof Refused && error.reason.code === "not_found") return EMPTY;
        throw error;
      },
    );
  }

  async activity(readerId: string): Promise<readonly MonthActivity[]> {
    return (await this.read(readerId, "/v1/activity")) as readonly MonthActivity[];
  }

  async totals(readerId: string, from: IsoDate, to: IsoDate): Promise<SpanTotals> {
    return (await this.read(readerId, `/v1/totals?${new URLSearchParams({ from, to })}`)) as SpanTotals;
  }

  private async pdf(readerId: string, path: string): Promise<Blob> {
    const response = await this.send(readerId, "GET", path);
    if (!response.ok) throw await refusalIn(response);
    return response.blob();
  }

  async customerStatement(readerId: string, statement: StatementOf): Promise<CustomerStatement> {
    return (await this.read(readerId, accountOf(statement))) as CustomerStatement;
  }

  async aging(readerId: string, side: AgingSide, on: IsoDate): Promise<Aging> {
    return (await this.read(readerId, `/v1/aging?${new URLSearchParams({ side, on })}`)) as Aging;
  }

  async vendorTotals(readerId: string, year: number): Promise<VendorTotals> {
    return (await this.read(readerId, `/v1/vendor-totals?year=${year}`)) as VendorTotals;
  }

  async vendorPayments(readerId: string, vendorId: string, year: number): Promise<readonly VendorPayment[]> {
    return ((await this.read(readerId, `/v1/vendors/${segment(vendorId)}/payments?year=${year}`)) as { readonly payments: readonly VendorPayment[] }).payments;
  }

  async journalFile(readerId: string, from: IsoDate, to: IsoDate): Promise<string> {
    const response = await this.send(readerId, "GET", `/v1/entries/file?${new URLSearchParams({ from, to })}`);
    if (!response.ok) throw await refusalIn(response);
    return response.text();
  }

  async paymentFile(readerId: string, runId: string): Promise<string> {
    const response = await this.send(readerId, "GET", `/v1/payment-runs/${segment(runId)}/file`);
    if (!response.ok) throw await refusalIn(response);
    return response.text();
  }

  async search(readerId: string, text: string): Promise<Slice> {
    // In the body, because addresses end up in logs. It changes nothing, so its key means nothing.
    return (await (await this.command(readerId, crypto.randomUUID(), "POST", "/v1/search", { q: text })).json()) as Slice;
  }

  /** The server is ours, and its specs check its answers against the interface's types. */
  private async read(readerId: string, path: string): Promise<unknown> {
    const response = await this.send(readerId, "GET", path);
    if (!response.ok) throw await refusalIn(response);
    return response.json();
  }

  async execute({ key, actorId, command, code }: Request): Promise<Outcome> {
    const { method, path, body } = callFor(command);
    return (await (await this.command(actorId, key, method, path, body, code)).json()) as Outcome;
  }

  private async command(actorId: string, key: string, method: string, path: string, body: object, code?: string): Promise<Response> {
    const response = await this.send(actorId, method, path, { key, body: JSON.stringify(body), ...(code ? { code } : {}) });
    if (!response.ok) throw await refusalIn(response);
    return response;
  }

  private async send(actorId: string, method: string, path: string, command?: { key: string; body: string; code?: string }): Promise<Response> {
    if (!this.options.reachable()) throw new Unreachable();
    const response = await this.options
      .fetch(path, {
        method,
        headers: {
          ...OURS,
          "X-Northstar-Person": actorId,
          ...(command ? { "Content-Type": "application/json", "Idempotency-Key": command.key } : {}),
          ...(command?.code ? { "X-Northstar-Code": command.code } : {}),
        },
        ...(command ? { body: command.body } : {}),
        cache: "no-store",
      })
      .catch(() => {
        throw new Unreachable();
      });
    // A wrong code is refused with the same status, and ends no session.
    if (response.status === 401 && !ABOUT_CODES.has((await errorIn(response.clone())).code)) {
      this.options.onSignedOut();
      throw new SignedOut();
    }
    // It may or may not have been done. The key makes asking again safe.
    if (response.status >= 500) throw new Unreachable();
    return response;
  }
}
