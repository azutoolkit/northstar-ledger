import type { Books } from "./books";
import { findById } from "./books";
import type { IsoDate } from "./calendar";
import { type DepositRequest, requestDue } from "./deposit-requests";
import { type Invoice, type InvoiceItem, amountCredited, amountDeposited, amountPaid, invoiceDue, invoiceNumber, invoiceTotal, salesTax, subtotal } from "./invoices";
import type { Color } from "./letterhead";
import { type Cents, ZERO } from "./money";

/** What an item says on paper. Which account it is for concerns nobody but the company. */
type PaperItem = Omit<InvoiceItem, "account">;

/** An invoice as its customer sees it, and nothing else of the books. A deposit request is shown the same way, and says so. `server/src/ledger/paper.cr` makes the same. */
export interface Paper {
  readonly company: string;
  readonly color: Color;
  readonly address?: string;
  readonly instructions?: string;
  readonly customer: string;
  readonly customerAddress?: string;
  readonly number: string;
  readonly issueDate: IsoDate;
  readonly dueDate: IsoDate;
  readonly items: readonly PaperItem[];
  readonly taxBps: number;
  readonly subtotal: Cents;
  readonly tax: Cents;
  readonly total: Cents;
  readonly paid: Cents;
  /** What deposits cover. Missing for none. */
  readonly deposited?: Cents;
  readonly credited: Cents;
  readonly due: Cents;
  readonly state: Invoice["state"];
  /** It asks for a deposit, and is no invoice. */
  readonly request?: true;
}

type Head = Pick<Paper, "company" | "color" | "address" | "instructions" | "customer" | "customerAddress">;

/** Who sends it to whom. */
function headOf({ letterhead, customers }: Pick<Books, "letterhead" | "customers">, company: string, customerId: string): Head {
  const customer = findById(customers, customerId);
  return {
    company,
    color: letterhead.color,
    ...(letterhead.address ? { address: letterhead.address } : {}),
    ...(letterhead.instructions ? { instructions: letterhead.instructions } : {}),
    customer: customer?.name ?? "",
    ...(customer?.address ? { customerAddress: customer.address } : {}),
  };
}

export function paperOf(books: Pick<Books, "letterhead" | "customers">, company: string, invoice: Invoice): Paper {
  return {
    ...headOf(books, company, invoice.customerId),
    number: invoiceNumber(invoice),
    issueDate: invoice.issueDate,
    dueDate: invoice.dueDate,
    items: invoice.items.map(({ description, quantity, unitPrice }) => ({ description, quantity, unitPrice })),
    taxBps: invoice.taxBps,
    subtotal: subtotal(invoice),
    tax: salesTax(invoice),
    total: invoiceTotal(invoice),
    paid: amountPaid(invoice),
    ...(invoice.deposited ? { deposited: amountDeposited(invoice) } : {}),
    credited: amountCredited(invoice),
    due: invoiceDue(invoice),
    state: invoice.state,
  };
}

export function requestPaper(books: Pick<Books, "letterhead" | "customers">, company: string, request: DepositRequest): Paper {
  const { amount } = request;
  return {
    ...headOf(books, company, request.customerId),
    number: String(request.number),
    issueDate: request.on,
    dueDate: request.dueDate,
    items: [{ description: request.description, quantity: 1, unitPrice: amount }],
    taxBps: 0,
    subtotal: amount,
    tax: ZERO,
    total: amount,
    paid: request.depositId === undefined ? ZERO : amount,
    credited: ZERO,
    due: requestDue(request),
    state: request.withdrawn ? "VOID" : "ISSUED",
    request: true,
  };
}

export const paperTitle = ({ request, number }: Pick<Paper, "request" | "number">): string => `${request ? "Deposit request" : "Invoice"} ${number}`;

/** "invoice-1001". */
export const paperFile = ({ request, number }: Pick<Paper, "request" | "number">): string => `${request ? "deposit-request" : "invoice"}-${number}`;

/** What whoever got a request might take it for. */
export const REQUEST_NOTE = "This is not an invoice. What you pay is kept for you and taken off a later invoice.";

/** What is left to do about it, in a few words. */
export function standing({ state, due, request }: Pick<Paper, "state" | "due" | "request">): string {
  if (state === "VOID") return `${request ? "Withdrawn" : "Void"}. Nothing is to be paid`;
  if (state === "WRITTEN_OFF") return "Closed";
  return due > 0 ? (request ? "To be paid" : "Amount due") : "Paid. Thank you";
}
