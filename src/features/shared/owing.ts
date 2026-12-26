import { type Books, amountDue } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import { depositLeft, openDeposits } from "@/ledger/deposits";
import { invoiceDue } from "@/ledger/invoices";
import { type Cents, ZERO, add } from "@/ledger/money";
import { creditLeft } from "@/ledger/vendor-credits";

export interface Owing {
  readonly owed: Cents;
  /** The part whose day has passed. */
  readonly late: Cents;
  /** What goes the other way: credits of a vendor, or deposits of a customer. */
  readonly credit: Cents;
}

const NOTHING: Owing = { owed: ZERO, late: ZERO, credit: ZERO };

/** By vendor or customer. Everything open is always part of the books that are loaded, so this is all of it. */
export type OwingBy = ReadonlyMap<string, Owing>;

export const owingOf = (owing: OwingBy, id: string): Owing => owing.get(id) ?? NOTHING;

class Sums {
  readonly by = new Map<string, Owing>();

  add(id: string, more: Partial<Owing>): void {
    const sum = owingOf(this.by, id);
    this.by.set(id, { owed: add(sum.owed, more.owed ?? ZERO), late: add(sum.late, more.late ?? ZERO), credit: add(sum.credit, more.credit ?? ZERO) });
  }

  addDue(id: string, due: Cents, dueDate: IsoDate, today: IsoDate): void {
    if (due > 0) this.add(id, { owed: due, late: dueDate < today ? due : ZERO });
  }
}

export function owedToVendors(books: Pick<Books, "bills" | "vendorCredits">, today: IsoDate): OwingBy {
  const sums = new Sums();
  for (const bill of books.bills) sums.addDue(bill.vendorId, amountDue(bill), bill.dueDate, today);
  for (const credit of books.vendorCredits) if (creditLeft(credit) > 0) sums.add(credit.vendorId, { credit: creditLeft(credit) });
  return sums.by;
}

export function owedByCustomers(books: Pick<Books, "invoices" | "deposits">, today: IsoDate): OwingBy {
  const sums = new Sums();
  for (const invoice of books.invoices) sums.addDue(invoice.customerId, invoiceDue(invoice), invoice.dueDate, today);
  for (const deposit of openDeposits(books)) sums.add(deposit.customerId, { credit: depositLeft(deposit) });
  return sums.by;
}
