import type { Books } from "./books";
import { findById } from "./books";
import type { IsoDate } from "./calendar";
import { type Invoice, type InvoiceItem, amountCredited, amountDeposited, amountPaid, invoiceDue, invoiceNumber, invoiceTotal, salesTax, subtotal } from "./invoices";
import type { Color } from "./letterhead";
import type { Cents } from "./money";

/** What an item says on paper. Which account it is for concerns nobody but the company. */
type PaperItem = Omit<InvoiceItem, "account">;

/** An invoice as its customer sees it, and nothing else of the books. `server/src/ledger/paper.cr` makes the same. */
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
}

export function paperOf({ letterhead, customers }: Pick<Books, "letterhead" | "customers">, company: string, invoice: Invoice): Paper {
  const customer = findById(customers, invoice.customerId);
  return {
    company,
    color: letterhead.color,
    ...(letterhead.address ? { address: letterhead.address } : {}),
    ...(letterhead.instructions ? { instructions: letterhead.instructions } : {}),
    customer: customer?.name ?? "",
    ...(customer?.address ? { customerAddress: customer.address } : {}),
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

/** What is left to do about it, in a few words. */
export function standing({ state, due }: Pick<Paper, "state" | "due">): string {
  if (state === "VOID") return "Void. Nothing is to be paid";
  if (state === "WRITTEN_OFF") return "Closed";
  return due > 0 ? "Amount due" : "Paid. Thank you";
}
