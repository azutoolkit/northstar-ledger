import type { Books } from "@/ledger/books";
import type { Command, Outcome } from "@/ledger/commands";
import type { LedgerErrorCode } from "@/ledger/result";
import { type LedgerClient, Refused, type Request, type StatementImported, Unreachable, type WorkClient } from "./client";

export interface Call {
  readonly method: "POST" | "PUT";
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
    default:
      return invoiceCall(command);
  }
}

/** Callers may pass a whole proposal as its own terms. Only the four that can be corrected are sent. */
const termsOf = ({ amount, account, postingDate, dueDate }: NonNullable<Extract<Command, { type: "approve" }>["terms"]>) => ({
  amount,
  account,
  postingDate,
  dueDate,
});

type InvoiceCommand = Extract<Command, { readonly invoiceId: string }>;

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

const CODES = {
  not_found: true,
  already_decided: true,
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
const SERVER_CODES = new Set(["not_a_bill", "too_large", "reading_not_set_up", "not_a_statement"]);

const isCode = (code: unknown): code is LedgerErrorCode => typeof code === "string" && Object.hasOwn(CODES, code);
const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === "object" && value !== null;

/** Reads `{ error: { code, message } }`. Anything else is a refusal we cannot explain. */
async function refusalIn(response: Response): Promise<Refused> {
  const body: unknown = await response.json().catch(() => null);
  const error = isRecord(body) && isRecord(body.error) ? body.error : {};
  return new Refused({
    code: isCode(error.code) ? error.code : "invalid_input",
    message: (isCode(error.code) || SERVER_CODES.has(String(error.code))) && typeof error.message === "string" ? error.message : "The ledger did not accept this.",
  });
}

export interface HttpOptions {
  /** The token of one person. `fresh` asks for a new one, because the last was not accepted. */
  readonly token: (actorId: string, fresh: boolean) => Promise<string>;
  readonly fetch: typeof fetch;
  /** False makes every request fail, to see how the interface recovers. */
  readonly reachable: () => boolean;
}

/** Keeps the books on the server. */
export class HttpLedgerClient implements LedgerClient {
  readonly work: WorkClient = {
    addBill: async ({ key, actorId, name, content }) => void (await this.command(actorId, key, "POST", "/v1/documents", { name, content })),
    decideOnDocument: async ({ key, actorId, documentId, what }) => void (await this.command(actorId, key, "POST", `/v1/documents/${segment(documentId)}/${what}`, {})),
    importStatement: async ({ key, actorId, name, content }) =>
      (await (await this.command(actorId, key, "POST", "/v1/bank-lines/import", { name, content })).json()) as StatementImported,
  };

  constructor(private readonly options: HttpOptions) {}

  /** Everybody in a company sees the same books, so it does not matter which of them asks. */
  async load(readerId: string): Promise<Books> {
    let response = await this.send(readerId, false, "GET", "/v1/books");
    if (response.status === 401) response = await this.send(readerId, true, "GET", "/v1/books");
    if (!response.ok) throw await refusalIn(response);
    // The server is ours and its answers are checked against the interface's types by its specs.
    return (await response.json()) as Books;
  }

  async execute({ key, actorId, command }: Request): Promise<Outcome> {
    const { method, path, body } = callFor(command);
    return (await (await this.command(actorId, key, method, path, body)).json()) as Outcome;
  }

  private async command(actorId: string, key: string, method: string, path: string, body: object): Promise<Response> {
    const response = await this.send(actorId, false, method, path, { key, body: JSON.stringify(body) });
    if (!response.ok) throw await refusalIn(response);
    return response;
  }

  private async send(actorId: string, fresh: boolean, method: string, path: string, command?: { key: string; body: string }): Promise<Response> {
    if (!this.options.reachable()) throw new Unreachable();
    const token = await this.options.token(actorId, fresh);
    const response = await this.options
      .fetch(path, {
        method,
        headers: {
          Authorization: `Bearer ${token}`,
          ...(command ? { "Content-Type": "application/json", "Idempotency-Key": command.key } : {}),
        },
        ...(command ? { body: command.body } : {}),
        cache: "no-store",
      })
      .catch(() => {
        throw new Unreachable();
      });
    // It may or may not have been done. The key makes asking again safe.
    if (response.status >= 500) throw new Unreachable();
    return response;
  }
}
