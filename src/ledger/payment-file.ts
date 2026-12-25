import type { BankAccount, BankFile, BankFileSettings } from "./bank-file";
import { type Books, findById } from "./books";
import { dateOf } from "./calendar";
import { movedVendors } from "./payment-runs";
import { type Result, fail, ok } from "./result";
import type { VendorAccount } from "./vendor-accounts";

/** Tells the files of one day apart. */
const MARKS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";

/**
 * What somebody brings to the bank for a released payment. The server writes it when the payment is released and keeps it; this
 * gives the same every time, because nothing in it changes afterwards.
 */
export function paymentFile(books: Books, runId: string, settings: BankFileSettings, numbersOf: (account: VendorAccount) => BankAccount): Result<BankFile> {
  const run = findById(books.paymentRuns, runId);
  if (!run) return fail("not_found", "This payment does not exist.");
  const { releasedAt, payOn } = run;
  if (run.way !== "FILE" || run.status !== "RELEASED" || !releasedAt || !payOn) return fail("wrong_state", "There is no file for this payment.");
  const [moved] = movedVendors(books, run);
  if (moved) return fail("bank_unverified", `The bank details of ${moved.name} changed since. Cancel this payment and prepare it again.`);
  const payments = run.items.flatMap(({ accountId, amount, number }) => {
    const account = findById(books.vendorAccounts, accountId);
    return account ? [{ holder: account.holder, account: numbersOf(account), business: account.business, amount, reference: number }] : [];
  });
  return ok({ settings, number: run.number, createdOn: dateOf(releasedAt), createdAt: releasedAt.slice(11, 16).replace(":", ""), modifier: MARKS[(run.number - 1) % MARKS.length] ?? "A", payOn, payments });
}
