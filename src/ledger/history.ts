import type { AccountCode } from "./accounts";
import { type Books, amountDue } from "./books";
import { isIsoDate } from "./calendar";
import { isDiscarded } from "./invoices";
import { type Place, comparePlaces, newestFirst, placeOfBill, placeOfCredit, placeOfEntry, placeOfInvoice, placeOfLine, placeOfRequest } from "./order";
import { type Result, fail, ok } from "./result";
import { type Roots, type Slice, closureOf } from "./working-set";

export const PAGE_SIZE = 50;

/** A list that goes back to the first day, newest first. */
export type History =
  | { readonly list: "entries"; readonly account?: AccountCode }
  | { readonly list: "bills"; readonly show: "all" | "paid"; readonly vendorId?: string }
  | { readonly list: "invoices"; readonly customerId?: string }
  | { readonly list: "vendorCredits"; readonly vendorId?: string }
  | { readonly list: "deposits"; readonly customerId?: string }
  | { readonly list: "depositRequests"; readonly customerId?: string }
  /** The lines that are matched. */
  | { readonly list: "bankLines" };

interface Lists {
  readonly entries: Books["journal"][number];
  readonly bills: Books["bills"][number];
  readonly invoices: Books["invoices"][number];
  readonly bankLines: Books["bankLines"][number];
  readonly vendorCredits: Books["vendorCredits"][number];
  readonly deposits: Books["deposits"][number];
  readonly depositRequests: Books["depositRequests"][number];
}

type Listing = { readonly [List in keyof Lists]: (books: Slice, history: Extract<History, { list: List }>) => readonly Lists[List][] };

/** One vendor or customer, or everybody. */
const isOf = (wanted: string | undefined, id: string): boolean => wanted === undefined || wanted === id;

const ROWS: Listing = {
  entries: (books, { account }) => (account ? books.journal.filter((entry) => entry.lines.some((line) => line.account === account)) : books.journal),
  bills: (books, { show, vendorId }) => books.bills.filter((bill) => (show === "all" || (!bill.voided && amountDue(bill) === 0)) && isOf(vendorId, bill.vendorId)),
  invoices: (books, { customerId }) => books.invoices.filter((invoice) => !isDiscarded(invoice) && isOf(customerId, invoice.customerId)),
  bankLines: (books) => books.bankLines.filter((line) => line.match),
  vendorCredits: (books, { vendorId }) => books.vendorCredits.filter((credit) => isOf(vendorId, credit.vendorId)),
  deposits: (books, { customerId }) => books.deposits.filter((deposit) => isOf(customerId, deposit.customerId)),
  depositRequests: (books, { customerId }) => books.depositRequests.filter((request) => isOf(customerId, request.customerId)),
};

const PLACES: { readonly [List in keyof Lists]: (item: Lists[List]) => Place } = {
  entries: placeOfEntry,
  bills: placeOfBill,
  invoices: placeOfInvoice,
  bankLines: placeOfLine,
  vendorCredits: placeOfCredit,
  deposits: placeOfCredit,
  depositRequests: placeOfRequest,
};

/** A place, written so it can go into an address. */
export const cursorOf = (place: Place): string => place.join("~");

export function placeIn(cursor: string): Result<Place> {
  const [on = "", number = "", ...id] = cursor.split("~");
  return isIsoDate(on) && /^\d{1,18}$/.test(number) && id.length > 0 ? ok([on, Number(number), id.join("~")]) : fail("invalid_input", "This is not a place in the list.");
}

/** What these books hold of a list, down to a place. Below it, something may be missing. */
export function rowsOf<List extends keyof Lists>(books: Slice, history: Extract<History, { list: List }>, downTo?: string): readonly Lists[List][] {
  const placeOf = PLACES[history.list] as (item: Lists[List]) => Place;
  const rows = newestFirst((ROWS[history.list] as Listing[List])(books, history), placeOf);
  const end = downTo === undefined ? undefined : placeIn(downTo);
  return end?.ok ? rows.filter((row) => comparePlaces(placeOf(row), end.value) <= 0) : rows;
}

export interface HistoryPage {
  /** The rows, with everything their drawers show. */
  readonly rows: Slice;
  /** The place of the last row. Missing when nothing comes after it. */
  readonly next?: string;
}

const ROOTS: { readonly [List in keyof Lists]: keyof Roots } = { entries: "journal", bills: "bills", invoices: "invoices", bankLines: "bankLines", vendorCredits: "vendorCredits", deposits: "deposits", depositRequests: "depositRequests" };

/** One page, from books that hold everything. */
export function pageOf(books: Books, history: History, after?: string): Result<HistoryPage> {
  const start = after === undefined ? undefined : placeIn(after);
  if (start && !start.ok) return start;
  const placeOf = PLACES[history.list] as (item: Lists[keyof Lists]) => Place;
  const rows: readonly Lists[keyof Lists][] = rowsOf(books, history);
  const left = start ? rows.filter((row) => comparePlaces(placeOf(row), start.value) > 0) : rows;
  const page = left.slice(0, PAGE_SIZE);
  const last = page.at(-1);
  return ok({
    rows: closureOf(books, { [ROOTS[history.list]]: page.map((row) => row.id) }),
    ...(last && left.length > page.length ? { next: cursorOf(placeOf(last)) } : {}),
  });
}
