import type { DepositRequest } from "./deposit-requests";
import type { Deposit } from "./deposits";
import type { Bill, Proposal } from "./books";
import type { BankLine } from "./bank";
import type { IsoDate } from "./calendar";
import type { Invoice } from "./invoices";
import type { JournalEntry } from "./journal";
import type { VendorCredit } from "./vendor-credits";

/** Where something stands in a list with the newest first. No two things share a place, so a list can be cut anywhere. */
export type Place = readonly [on: IsoDate, number: number, id: string];

/** Drafts have no number yet, and stand before the invoices of their day. */
const NO_NUMBER = 2_147_483_647;

export const placeOfEntry = ({ postingDate, number, id }: JournalEntry): Place => [postingDate, number, id];
export const placeOfBill = ({ billDate, id }: Bill): Place => [billDate, 0, id];
export const placeOfProposal = ({ billDate, id }: Proposal): Place => [billDate, 0, id];
export const placeOfInvoice = ({ issueDate, number, id }: Invoice): Place => [issueDate, number ?? NO_NUMBER, id];
export const placeOfLine = ({ on, id }: BankLine): Place => [on, 0, id];

export const placeOfCredit = ({ on, id }: VendorCredit | Deposit): Place => [on, 0, id];

export const placeOfRequest = ({ on, number, id }: DepositRequest): Place => [on, number, id];

/** Below zero when `a` comes first. Ids are compared by their characters, as PostgreSQL does with `COLLATE "C"`. */
export function comparePlaces(a: Place, b: Place): number {
  for (const index of [0, 1, 2] as const) if (a[index] !== b[index]) return a[index] < b[index] ? 1 : -1;
  return 0;
}

export const newestFirst = <T>(items: readonly T[], placeOf: (item: T) => Place): readonly T[] =>
  items.toSorted((a, b) => comparePlaces(placeOf(a), placeOf(b)));
