import Link from "next/link";
import type { ReactNode } from "react";
import { type Books, personName } from "@/ledger/books";
import type { JournalEntry } from "@/ledger/journal";
import { Section } from "./facts";
import { shortDate } from "./format";
import { linkStyle } from "./link-style";

interface EntryHistoryProps {
  readonly books: Books;
  /** Oldest first. */
  readonly entries: readonly JournalEntry[];
  /** What can still be done about an entry, if anything. */
  readonly action?: (entry: JournalEntry) => ReactNode;
}

/** What a bill, an invoice or a bank line has posted. */
export function EntryHistory({ books, entries, action }: EntryHistoryProps) {
  return (
    <Section title="History">
      <ol className="space-y-3">
        {entries.map((entry) => (
          <li key={entry.id} className="grid grid-cols-[3.25rem_1fr_auto] gap-x-3">
            <time dateTime={entry.postingDate} className="text-muted">{shortDate(entry.postingDate)}</time>
            <span className="min-w-0">
              <Link href={`/ledger?entry=${entry.id}`} className={linkStyle}>
                {entry.description}
              </Link>
              <span className="block text-muted">Entry {entry.number}, by {personName(books, entry.actorId)}</span>
            </span>
            {action?.(entry)}
          </li>
        ))}
      </ol>
    </Section>
  );
}
