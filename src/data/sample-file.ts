import { type BankFileSettings, writeBankFile } from "@/ledger/bank-file";
import type { Books } from "@/ledger/books";
import { paymentFile } from "@/ledger/payment-file";
import type { Result } from "@/ledger/result";

/** The server's sample has the same (`Samples::CreateService`). No bank has this number. */
const SETTINGS: BankFileSettings = { bankName: "Sample Bank", routing: "123456780", originId: "123456780", companyId: "1234567890", companyName: "Sample Company" };

/** The file of a payment of the sample company, with made-up account numbers. */
export function sampleFile(books: Books, runId: string): Result<string> {
  const file = paymentFile(books, runId, SETTINGS, ({ last4, kind }) => ({ routing: "123456780", number: `55500${last4}`, kind }));
  return file.ok ? { ok: true, value: writeBankFile(file.value) } : file;
}
