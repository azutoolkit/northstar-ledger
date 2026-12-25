import type { AccountKind, BankAccount } from "./bank-file";
import { type Books, type Vendor, findById } from "./books";

/** Where a vendor is paid. The numbers are not in here: only what may be shown. */
export interface VendorAccount {
  readonly id: string;
  readonly vendorId: string;
  readonly holder: string;
  readonly last4: string;
  readonly kind: AccountKind;
  /** Of a business, or of a person. */
  readonly business: boolean;
  /** Nothing is paid to one that waits. Those that were replaced are not in the books any more. */
  readonly status: "WAITING" | "CONFIRMED" | "REPLACED";
  readonly enteredBy: string;
  readonly enteredAt: string;
  readonly confirmedBy?: string;
  readonly confirmedAt?: string;
}

/** What somebody enters. It is sent once, and never comes back. */
export interface VendorDetails extends BankAccount {
  readonly holder: string;
  readonly business: boolean;
}

export const vendorAccount = (books: Books, vendorId: string, status: "WAITING" | "CONFIRMED"): VendorAccount | undefined =>
  books.vendorAccounts.find((account) => account.vendorId === vendorId && account.status === status);

/** Whether the bills of the vendor name another account. Paying this one would get round whoever approved them. */
export const isAgainstBills = ({ bankLast4 }: Vendor, { last4 }: Pick<VendorAccount, "last4">): boolean => bankLast4 !== "" && bankLast4 !== last4;

/** Where the vendor may be paid from here, or undefined while that is not settled. */
export function payableAccount(books: Books, vendorId: string): VendorAccount | undefined {
  const vendor = findById(books.vendors, vendorId);
  const account = vendorAccount(books, vendorId, "CONFIRMED");
  return vendor && account && !isAgainstBills(vendor, account) ? account : undefined;
}
