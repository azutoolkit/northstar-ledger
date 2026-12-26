import { type AccountCode, isOwnAccount, categoryOf } from "./accounts";
import type { Way } from "./payment-runs";
import { type Bill, type Books, type Vendor, findById } from "./books";
import type { IsoDate } from "./calendar";
import { amountText, quoted } from "./csv";
import { type Cents, ZERO, cents, subtract, sumBy } from "./money";
import { getsForm } from "./vendors";

/** What went to a vendor in a year. The server adds the same up in `server/src/services/books/vendor_paid.cr`. */
export interface VendorTotal {
  readonly vendorId: string;
  /** Every payment made in the year that was not taken back and did not come back. */
  readonly paid: Cents;
  /** The part of it that was paid by card or PayPal. */
  readonly byCard: Cents;
  /** What the vendor sent back in the year, for a credit. */
  readonly refunded: Cents;
  /** Some of it was for what forms are often for. */
  readonly asks: boolean;
}

export interface VendorTotals {
  readonly year: number;
  readonly vendors: readonly VendorTotal[];
}

export interface VendorPayment {
  readonly id: string;
  readonly billId: string;
  readonly number: string;
  readonly on: IsoDate;
  readonly amount: Cents;
  readonly via?: Way;
  readonly byCard?: true;
}

/** What forms are often for: rent, and the work of somebody who is not an employee. */
export const ASKING_ACCOUNTS: readonly AccountCode[] = ["5020", "5040", "5070", "5080"];

const yearOf = (day: IsoDate): number => Number(day.slice(0, 4));

/** Nobody knows what a bill from before these books was for, so it asks. */
function mayNeedForm(bill: Bill): boolean {
  const accounts = bill.split ? bill.split.map(({ account }) => account) : [bill.account];
  return bill.opening === true || accounts.some((code) => ASKING_ACCOUNTS.includes(code) || (isOwnAccount(code) && categoryOf(code) === "Expense"));
}

/**
 * What the bank shows, and nobody had written down before, was paid on the bank's day. When that month was locked by then, the
 * payment is posted to a later one, perhaps of another year.
 */
function bankDays(bankLines: Books["bankLines"]): ReadonlyMap<string, IsoDate> {
  return new Map(bankLines.filter(({ match }) => match?.how.kind === "bills").map(({ id, on }) => [id, on]));
}

/** The payments of a year that count, by the day they were made. */
export function vendorPaymentsOf(books: Pick<Books, "bills" | "billPayments" | "bankLines">, vendorId: string, year: number): readonly VendorPayment[] {
  const bills = new Map(books.bills.filter((bill) => bill.vendorId === vendorId).map((bill) => [bill.id, bill]));
  const days = bankDays(books.bankLines);
  return books.billPayments
    .flatMap(({ id, billId, on: posted, amount, via, byCard, returnedOn, bankLineId }) => {
      const on = days.get(bankLineId ?? "") ?? posted;
      const bill = bills.get(billId);
      return bill && !returnedOn && yearOf(on) === year ? [{ id, billId, number: bill.number, on, amount, ...(via ? { via } : {}), ...(byCard ? { byCard } : {}) }] : [];
    })
    .toSorted((a, b) => (a.on === b.on ? (a.id < b.id ? -1 : 1) : a.on < b.on ? -1 : 1));
}

export function vendorTotalsOf(books: Pick<Books, "bills" | "billPayments" | "bankLines" | "vendorCredits" | "vendors">, year: number): VendorTotals {
  const dayOf = new Map(books.bankLines.map(({ id, on }) => [id, on]));
  const vendors = books.vendors.flatMap(({ id: vendorId }) => {
    const payments = vendorPaymentsOf(books, vendorId, year);
    const refunds = books.vendorCredits.filter((credit) => credit.vendorId === vendorId).flatMap((credit) => credit.refunds.filter(({ lineId, on }) => yearOf(dayOf.get(lineId) ?? on) === year));
    if (payments.length === 0 && refunds.length === 0) return [];
    return [{
      vendorId,
      paid: sumBy(payments, ({ amount }) => amount),
      byCard: sumBy(payments.filter(({ byCard }) => byCard), ({ amount }) => amount),
      refunded: sumBy(refunds, ({ amount }) => amount),
      asks: payments.some(({ billId }) => {
        const bill = findById(books.bills, billId);
        return bill !== undefined && mayNeedForm(bill);
      }),
    }];
  });
  return { year, vendors: vendors.toSorted((a, b) => (a.vendorId < b.vendorId ? -1 : 1)) };
}

export interface FormLimit {
  readonly amount: Cents;
  /** False for a year whose limit was not published when this was written. */
  readonly isKnown: boolean;
}

const LAST_KNOWN = 2027;

/** From how much in a year a vendor gets a form. The amount follows prices from 2027 on. */
export function formLimit(year: number): FormLimit {
  return { amount: cents(year <= 2025 ? 60_000 : year === 2026 ? 200_000 : 210_000), isKnown: year <= LAST_KNOWN };
}

/** That somebody took a file with full tax numbers out of here. */
export interface TaxFile {
  readonly year: number;
  readonly vendors: number;
  readonly madeBy: string;
  readonly madeAt: string;
}

export type MissingDetail = "legal name" | "address" | "tax number";

export interface FormRow {
  readonly vendor: Vendor;
  readonly total: VendorTotal;
  /** What a form would say: without what was paid by card. */
  readonly counted: Cents;
  readonly reaches: boolean;
  readonly missing: readonly MissingDetail[];
}

export interface FormReport {
  readonly limit: FormLimit;
  /** Vendors who get a form once they reach the limit. Those who do come first. */
  readonly marked: readonly FormRow[];
  /** Vendors nobody has decided on, who were paid for what forms are often for. */
  readonly toCheck: readonly FormRow[];
}

const missingOf = ({ legalName, address, taxNumberLast4 }: Vendor): readonly MissingDetail[] => [
  ...(legalName ? [] : ["legal name" as const]),
  ...(address ? [] : ["address" as const]),
  ...(taxNumberLast4 ? [] : ["tax number" as const]),
];

export function formReport(vendors: readonly Vendor[], { year, vendors: totals }: VendorTotals): FormReport {
  const limit = formLimit(year);
  const known = new Map(totals.map((total) => [total.vendorId, total]));
  const rows = vendors
    .map((vendor): FormRow => {
      const total = known.get(vendor.id) ?? { vendorId: vendor.id, paid: ZERO, byCard: ZERO, refunded: ZERO, asks: false };
      const counted = subtract(total.paid, total.byCard);
      return { vendor, total, counted, reaches: counted >= limit.amount, missing: missingOf(vendor) };
    })
    .toSorted((a, b) => b.counted - a.counted || a.vendor.name.localeCompare(b.vendor.name));
  return {
    limit,
    marked: rows.filter(({ vendor }) => getsForm(vendor)),
    toCheck: rows.filter(({ vendor, total }) => vendor.taxForm === undefined && total.asks),
  };
}

export const FORM_NAMES = { SERVICES: "1099-NEC", RENT: "1099-MISC" } as const;

/** The same columns as the server's file with full numbers, in `server/src/services/vendor_tax_files/create_service.cr`. */
export const FORM_COLUMNS = ["Year", "Form", "Legal name", "Vendor", "Tax number", "Number of", "Address", "Email", "Amount", "Paid by card", "Sent back", "Reaches the limit"] as const;

/** For a spreadsheet. Of a tax number it has the last four digits. */
export function formsCsv(year: number, marked: readonly FormRow[]): string {
  const rows = marked.map(({ vendor, total, counted, reaches }) => [
    String(year), FORM_NAMES[vendor.taxForm === "RENT" ? "RENT" : "SERVICES"], vendor.legalName ?? "", vendor.name, vendor.taxNumberLast4 ? `ends in ${vendor.taxNumberLast4}` : "",
    vendor.taxNumberKind ? { BUSINESS: "a business", PERSON: "a person" }[vendor.taxNumberKind] : "", (vendor.address ?? "").replaceAll("\n", ", "), vendor.email ?? "",
    amountText(counted), amountText(total.byCard), amountText(total.refunded), reaches ? "yes" : "no",
  ]);
  return [FORM_COLUMNS, ...rows].map((cells) => `${cells.map(quoted).join(",")}\r\n`).join("");
}
