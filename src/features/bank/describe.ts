import type { BankLine } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import type { JournalEntry } from "@/ledger/journal";
import { longDate } from "@/features/shared/format";

export const lineSubtitle = (line: BankLine): string => `${line.amount > 0 ? "Came in" : "Went out"} on ${longDate(line.on)}`;

/** Everything this line has posted, with the payments it recorded and what was undone. */
export function lineEntries(books: Books, line: BankLine): readonly JournalEntry[] {
  const made = new Set(line.match?.entryIds);
  return books.journal.filter((entry) => made.has(entry.id) || entry.source.id === line.id);
}
