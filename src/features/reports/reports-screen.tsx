"use client";

import { Download, Printer } from "lucide-react";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { today } from "@/data/clock";
import { useTotals } from "@/data/use-totals";
import { longDate } from "@/features/shared/format";
import { BUTTON_LINK } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import type { Books } from "@/ledger/books";
import { ZERO, formatMoney } from "@/ledger/money";
import { type Span, neighbour, readSpan, spanAround, spanKey, spanName } from "@/ledger/spans";
import { statementsOf, type SpanTotals, statementsCsv, unusedUp } from "@/ledger/statements";
import { Button, IconButton } from "@/ui/button";
import { saveFile } from "@/ui/save-file";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { SpanPicker } from "@/features/shared/span-picker";
import { StatementTable } from "./statement-table";

/** Which days it is about is in the address, so a link or a bookmark opens the same report. */
export function ReportsScreen() {
  const span = readSpan(useSearchParams().get("period") ?? "") ?? spanAround("month", today());
  return <Page title="Reports" aside={
    <div className="flex flex-wrap gap-2">
      <Link href="/reports/aging" className={BUTTON_LINK}>Aging</Link>
      <Link href="/reports/1099" className={BUTTON_LINK}>1099</Link>
      <Link href="/export" className={BUTTON_LINK}>Accounting export</Link>
    </div>
  }>{(books) => <Reports key={spanKey(span)} books={books} span={span} />}</Page>;
}

function Reports({ books, span }: { readonly books: Books; readonly span: Span }) {
  const earlier = neighbour(span);
  const firstDay = books.periods[0]?.start;
  // Before the first day there is nothing to compare with.
  const comparable = firstDay !== undefined && earlier.to >= firstDay ? earlier : undefined;
  const now = useTotals(span);
  const before = useTotals(comparable);
  const isReady = now.totals && (!comparable || before.totals);

  return (
    <>
      <SpanPicker page="/reports" span={span} />
      {isReady && now.totals ? (
        <Statements books={books} span={span} earlier={comparable} now={now.totals} before={before.totals} />
      ) : now.isFailed || before.isFailed ? (
        <EmptyState
          title="The statements could not be loaded"
          action={
            <Button
              onClick={() => {
                now.reload();
                if (comparable) before.reload();
              }}
            >
              Try again
            </Button>
          }
        >
          Check your connection, then try again.
        </EmptyState>
      ) : (
        <SkeletonRows label="Loading the statements" />
      )}
    </>
  );
}

interface StatementsProps {
  readonly books: Books;
  readonly span: Span;
  readonly earlier: Span | undefined;
  readonly now: SpanTotals;
  readonly before: SpanTotals | undefined;
}

function Statements({ books, span, earlier, now, before }: StatementsProps) {
  const isRunning = span.to >= today();
  const kept = unusedUp(books.accounts, now);
  const names = { now: spanName(span), ...(earlier ? { before: spanName(earlier) } : {}) };
  return (
    <>
      <div className="mt-8 flex flex-wrap items-end justify-between gap-x-6 gap-y-3 px-3">
        <div>
          <p className="hidden text-base font-semibold print:block">{books.company}</p>
          <h2 className="text-base font-medium">{names.now}</h2>
          <p className="text-muted">{isRunning ? `Not over yet. These are the books as of ${longDate(today())}.` : `In US dollars, as of ${longDate(today())}.`}</p>
        </div>
        <div className="flex items-center gap-1 print:hidden">
          <IconButton label="Download as a spreadsheet" onClick={() => download(`statements-${spanKey(span)}.csv`, statementsCsv(books.accounts, names, now, before))}>
            <Download className="size-4" />
          </IconButton>
          <IconButton label="Print or save as PDF" onClick={() => window.print()}>
            <Printer className="size-4" />
          </IconButton>
        </div>
      </div>
      {kept > ZERO && (
        <p className="mt-4 px-3 text-pretty text-muted">
          Stock and equipment count as owned at what they cost, {formatMoney(kept)} together. The books do not post when stock is sold or equipment wears out, so the real profit is lower.
        </p>
      )}
      <div className="mt-10 space-y-14 print:space-y-0">
        {statementsOf(books.accounts).map((statement) => (
          <StatementTable key={statement.title} statement={statement} now={now} before={before} span={span} earlier={earlier} />
        ))}
      </div>
    </>
  );
}

function download(name: string, text: string): void {
  // The mark at the start tells Excel that this is UTF-8.
  saveFile(new Blob(["\uFEFF", text], { type: "text/csv;charset=utf-8" }), name);
}
