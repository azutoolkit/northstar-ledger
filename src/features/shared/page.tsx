"use client";

import { ChevronLeft } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Books } from "@/ledger/books";
import { Button } from "@/ui/button";
import { EmptyState, SkeletonRows } from "@/ui/states";

interface PageProps {
  readonly title: string;
  /** The list this is one of. */
  readonly from?: { readonly href: string; readonly label: string };
  readonly aside?: ReactNode;
  readonly children: (books: Books) => ReactNode;
}

/** The frame every screen shares, and the one place that decides between loading, unreachable and ready. */
export function Page({ title, from, aside, children }: PageProps) {
  const { books, unreachable, reload } = useLedger();
  return (
    <div className="mx-auto w-full max-w-4xl px-4 pt-5 pb-32 sm:px-8 md:pt-14 print:p-0">
      {from && (
        <p className="mb-2 px-3 print:hidden">
          <Link href={from.href} className="inline-flex items-center gap-1 text-muted transition hover:text-ink">
            <ChevronLeft aria-hidden className="-ml-1 size-4" />
            {from.label}
          </Link>
        </p>
      )}
      <header className="mb-7 print:hidden flex min-h-10 flex-wrap items-center justify-between gap-x-6 gap-y-3 px-3">
        <h1 className="min-w-0 wrap-anywhere text-title font-semibold">{title}</h1>
        {books && aside}
      </header>
      {books ? (
        children(books)
      ) : unreachable ? (
        <EmptyState title="The ledger could not be reached" action={<Button onClick={reload}>Try again</Button>}>
          Your books are unchanged. Check your connection, then try again.
        </EmptyState>
      ) : (
        <SkeletonRows label={`Loading ${title.toLowerCase()}`} />
      )}
    </div>
  );
}
