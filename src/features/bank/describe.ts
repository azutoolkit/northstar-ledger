import type { BankLine } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import type { JournalEntry } from "@/ledger/journal";
import { type Movement, SERVICE_NAMES } from "@/ledger/payouts";
import { longDate } from "@/features/shared/format";

export const lineSubtitle = (line: BankLine): string => `${line.amount > 0 ? "Came in" : "Went out"} on ${longDate(line.on)}`;

/** What a person should know before saying what it was. */
export function movementStory({ kind, amount, service, invoiceId, requestId }: Movement): string {
  const at = SERVICE_NAMES[service];
  switch (kind) {
    case "REFUND":
      return `Given back to the customer at ${at}.`;
    case "DISPUTE":
      return amount < 0 ? "The customer disputed this payment, and the money was taken back." : "This dispute was won, and the money is back.";
    case "PAYMENT":
      return `Paid at ${at} when ${requestId !== undefined ? "the deposit request was not open" : invoiceId === undefined ? "no invoice was open for it" : "the invoice was no longer open"}. If you give it back, do that at ${at}. The refund then appears here too.`;
    case "FEE":
      return `A fee of ${at}.`;
    case "OTHER":
      return `Northstar did not take this. It may be a sale from your own shop.`;
  }
}

/** Everything this line has posted, with the payments it recorded and what was undone. */
export function lineEntries(books: Books, line: BankLine): readonly JournalEntry[] {
  const made = new Set(line.match?.entryIds);
  return books.journal.filter((entry) => made.has(entry.id) || entry.source.id === line.id);
}
