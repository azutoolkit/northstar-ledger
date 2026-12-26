"use client";

import { useTaxFiles } from "@/data/use-vendor-totals";
import { dateTime, plural } from "@/features/shared/format";
import { type Books, personName } from "@/ledger/books";
import { Button } from "@/ui/button";

/** Who took out full tax numbers, for owners. Nothing is shown while nobody has. */
export function TakenFiles({ books }: { readonly books: Books }) {
  const { files, isFailed, reload } = useTaxFiles();
  if (isFailed) return <p className="mt-10 px-3">Who took out full tax numbers could not be loaded. <Button variant="ghost" onClick={reload}>Try again</Button></p>;
  if (!files || files.length === 0) return null;
  return (
    <section className="mt-10 print:hidden" aria-labelledby="taken-files">
      <h2 id="taken-files" className="px-3 text-base font-medium">Files with full tax numbers</h2>
      <p className="mt-1 max-w-prose px-3 text-pretty text-muted">Every time somebody took one out. If one is in your name and it was not you, change your password.</p>
      <ul className="mt-2">
        {files.map(({ year, vendors, madeBy, madeAt }) => (
          <li key={`${madeAt}-${madeBy}`} className="flex flex-wrap justify-between gap-x-4 border-b px-3 py-3 last:border-b-0">
            <span>{personName(books, madeBy)}, the list of {year}</span>
            <span className="text-muted">{dateTime(madeAt)}, {plural(vendors, "vendor", "vendors")}</span>
          </li>
        ))}
      </ul>
    </section>
  );
}
