import { type Books, type Slice, customerName, vendorName } from "./books";
import { invoiceLabel, isDiscarded } from "./invoices";
import type { SourceType } from "./journal";
import { cents, formatMoney } from "./money";
import { type Place, newestFirst, placeOfBill, placeOfCredit, placeOfEntry, placeOfInvoice, placeOfLine, placeOfProposal } from "./order";
import { EMPTY } from "./working-set";

export const MIN_SEARCH = 2;
const MOST_PER_LIST = 6;

/** Entries whose document is found by the same words. */
const FOUND_ELSEWHERE: ReadonlySet<SourceType> = new Set(["BILL", "INVOICE", "SETTLEMENT", "BANK", "VENDOR_CREDIT"]);

/** The newest few of everything that mentions a text, in the order the books keep them. */
export function searchBooks(books: Books, text: string): Slice {
  const wanted = text.trim().toLowerCase();
  if (wanted.length < MIN_SEARCH) return EMPTY;
  const has = (...fields: readonly string[]): boolean => fields.some((field) => field.toLowerCase().includes(wanted));
  const newest = <T>(items: readonly T[], placeOf: (item: T) => Place, matches: (item: T) => boolean): readonly T[] => {
    const found = new Set(newestFirst(items.filter(matches), placeOf).slice(0, MOST_PER_LIST));
    return items.filter((item) => found.has(item));
  };
  return {
    ...EMPTY,
    proposals: newest(books.proposals, placeOfProposal, (proposal) => proposal.status === "PENDING" && has(vendorName(books, proposal.vendorId), proposal.billNumber)),
    bills: newest(books.bills, placeOfBill, (bill) => has(vendorName(books, bill.vendorId), bill.number)),
    vendorCredits: newest(books.vendorCredits, placeOfCredit, (credit) => has(vendorName(books, credit.vendorId), credit.number)),
    invoices: newest(books.invoices, placeOfInvoice, (invoice) => !isDiscarded(invoice) && has(customerName(books, invoice.customerId), invoiceLabel(invoice))),
    bankLines: newest(books.bankLines, placeOfLine, (line) => has(line.description, formatMoney(cents(Math.abs(line.amount))))),
    journal: newest(books.journal, placeOfEntry, (entry) => !FOUND_ELSEWHERE.has(entry.source.type) && has(entry.description, String(entry.number))),
  };
}
