import { type Books, findById } from "./books";
import { type IsoDate, dateOf } from "./calendar";
import type { Applied, Context } from "./commands";
import { type Cents, MOST, ZERO, formatMoney } from "./money";
import { plainLine } from "./names";
import { type Result, fail, ok } from "./result";

/** Asks a customer to pay ahead. It is no invoice: nobody owes anything, and nothing is posted before it is paid. */
export interface DepositRequest {
  readonly id: string;
  readonly number: number;
  readonly customerId: string;
  readonly on: IsoDate;
  readonly dueDate: IsoDate;
  readonly amount: Cents;
  /** What it is for, as the customer reads it. */
  readonly description: string;
  readonly preparedBy: string;
  readonly withdrawn: boolean;
  /** The deposit that paid it. */
  readonly depositId?: string;
  readonly revision: number;
}

export type RequestCommand =
  /** Whoever makes a request chooses its id. */
  | { readonly type: "request_deposit"; readonly requestId: string; readonly customerId: string; readonly amount: Cents; readonly description: string; readonly dueDate: IsoDate }
  | { readonly type: "withdraw_deposit_request"; readonly requestId: string; readonly revision: number };

export interface RequestOutcome {
  readonly kind: "deposit_request";
  readonly did: RequestCommand["type"];
  readonly request: DepositRequest;
}

const FIRST_NUMBER = 101;
export const LONGEST_DESCRIPTION = 200;

export const isOpenRequest = ({ withdrawn, depositId }: DepositRequest): boolean => !withdrawn && depositId === undefined;

/** What is still to be paid: all of it, or nothing. */
export const requestDue = (request: DepositRequest): Cents => (isOpenRequest(request) ? request.amount : ZERO);

export const requestLabel = ({ number }: DepositRequest): string => `Deposit request ${number}`;

export const openRequests = (books: Pick<Books, "depositRequests">, customerId?: string): readonly DepositRequest[] =>
  books.depositRequests.filter((request) => isOpenRequest(request) && (customerId === undefined || request.customerId === customerId));

const save = (books: Books, request: DepositRequest): Books => ({
  ...books,
  depositRequests: books.depositRequests.map((each) => (each.id === request.id ? { ...request, revision: request.revision + 1 } : each)),
});

/** Whether a deposit of this customer pays this request. It is paid in whole, or it stays open. */
export function payable(books: Books, requestId: string, customerId: string, amount: Cents): Result<DepositRequest> {
  const request = findById(books.depositRequests, requestId);
  if (!request) return fail("not_found", "This deposit request does not exist.");
  if (!isOpenRequest(request)) return fail("wrong_state", "This deposit request is not open.");
  if (request.customerId !== customerId) return fail("invalid_input", "This deposit request is for another customer.");
  if (request.amount !== amount) return fail("unbalanced", `This request is for ${formatMoney(request.amount)}. Keep the money without it, then withdraw the request.`);
  return ok(request);
}

export function paidBy(books: Books, requestId: string, depositId: string): Books {
  const request = findById(books.depositRequests, requestId);
  return request ? save(books, { ...request, depositId }) : books;
}

/** The deposit that paid it was taken back, so it is open again. */
export function unpaid(books: Books, depositId: string): Books {
  const request = books.depositRequests.find((each) => each.depositId === depositId);
  if (!request) return books;
  const { depositId: _paid, ...rest } = request;
  return save(books, rest);
}

function ask(books: Books, command: Extract<RequestCommand, { type: "request_deposit" }>, { actorId, now }: Context): Result<Applied> {
  const { requestId, customerId, amount, dueDate } = command;
  if (findById(books.depositRequests, requestId)) return fail("wrong_state", "This deposit request exists already.");
  if (!findById(books.customers, customerId)) return fail("invalid_input", "Choose a customer.");
  if (!Number.isInteger(amount) || amount <= 0 || amount > MOST) return fail("invalid_input", "The amount must be above zero.");
  const description = plainLine(command.description, LONGEST_DESCRIPTION);
  if (!description) return fail("invalid_input", `Say in up to ${LONGEST_DESCRIPTION} characters what the deposit is for.`);
  const on = dateOf(now);
  if (dueDate < on) return fail("invalid_input", "The day to pay by has passed.");
  const number = Math.max(books.lastRequest + 1, FIRST_NUMBER);
  const request: DepositRequest = { id: requestId, number, customerId, on, dueDate, amount, description, preparedBy: actorId, withdrawn: false, revision: 1 };
  return ok({
    books: { ...books, depositRequests: [...books.depositRequests, request], lastRequest: number },
    outcome: { kind: "deposit_request", did: command.type, request },
  });
}

function withdraw(books: Books, command: Extract<RequestCommand, { type: "withdraw_deposit_request" }>): Result<Applied> {
  const request = findById(books.depositRequests, command.requestId);
  if (!request) return fail("not_found", "This deposit request does not exist.");
  if (request.revision !== command.revision) return fail("stale", "This deposit request changed while you were looking. Review it again.");
  if (!isOpenRequest(request)) return fail("wrong_state", "This deposit request is not open.");
  const withdrawn: DepositRequest = { ...request, withdrawn: true };
  return ok({ books: save(books, withdrawn), outcome: { kind: "deposit_request", did: command.type, request: { ...withdrawn, revision: request.revision + 1 } } });
}

export const applyRequestCommand = (books: Books, command: RequestCommand, context: Context): Result<Applied> =>
  command.type === "request_deposit" ? ask(books, command, context) : withdraw(books, command);
