import Link from "next/link";
import { mediumDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import type { Cents } from "@/ledger/money";
import { type Span, spanName } from "@/ledger/spans";
import { type FilledPart, type SpanTotals, type Statement, type StatementRow, fill } from "@/ledger/statements";

interface StatementTableProps {
  readonly statement: Statement;
  readonly now: SpanTotals;
  readonly before: SpanTotals | undefined;
  readonly span: Span;
  readonly earlier: Span | undefined;
}

/** One statement, with the span before beside it. On paper each starts a page of its own. */
export function StatementTable({ statement, now, before, span, earlier }: StatementTableProps) {
  // A balance sheet is about one day. The others are about all of them.
  const nameOf = (days: Span): string => (statement.title === "Balance sheet" ? mediumDate(days.to) : spanName(days));
  const headingId = `statement-${statement.title.split(" ")[0]?.toLowerCase()}`;
  return (
    <section aria-labelledby={headingId} className="print:not-first:break-before-page">
      <h2 id={headingId} className="mb-3 px-3 text-base font-medium print:mt-6">{statement.title}</h2>
      <table aria-labelledby={headingId} className="w-full text-right">
        <thead className="align-bottom text-muted">
          <tr className="border-b">
            <th scope="col" className="px-3 py-2 text-left font-normal"><span className="sr-only">Line</span></th>
            <th scope="col" className="w-36 px-3 py-2 font-normal">{nameOf(span)}</th>
            {earlier && <th scope="col" className="w-36 px-3 py-2 font-normal max-sm:hidden print:table-cell">{nameOf(earlier)}</th>}
          </tr>
        </thead>
        {fill(statement, now, before).map((part) => (
          <Part key={part.total.label} part={part} />
        ))}
      </table>
    </section>
  );
}

function Part({ part: { title, rows, total } }: { readonly part: FilledPart }) {
  return (
    <tbody>
      {title && (
        <tr>
          <th scope="rowgroup" colSpan={3} className="px-3 pt-5 pb-1.5 text-left font-medium">{title}</th>
        </tr>
      )}
      {rows.map((row) => (
        <Row key={row.label} row={row} />
      ))}
      <Row row={total} isTotal isFinal={!title} />
    </tbody>
  );
}

function Row({ row, isTotal = false, isFinal = false }: { readonly row: StatementRow; readonly isTotal?: boolean; readonly isFinal?: boolean }) {
  const { label, account, now, before } = row;
  return (
    <tr className={isFinal ? "border-y-2 border-line-strong text-base font-semibold" : isTotal ? "border-t font-medium" : undefined}>
      <th scope="row" className={`px-3 text-left ${isFinal ? "py-3 font-semibold" : isTotal ? "pt-2.5 pb-3 font-medium" : "py-1.5 font-normal"}`}>
        {account ? <Link href={`/ledger?account=${account}`} className={`${linkStyle} print:no-underline`}>{label}</Link> : label}
        {/* On a phone the span before stands under the name. */}
        {before !== undefined && <span className="block text-xs font-normal text-muted sm:hidden print:hidden">Before: <Money amount={before} /></span>}
      </th>
      <Amount amount={now} />
      {before !== undefined && <Amount amount={before} isBefore />}
    </tr>
  );
}

function Amount({ amount, isBefore = false }: { readonly amount: Cents; readonly isBefore?: boolean }) {
  return <td className={`px-3 whitespace-nowrap ${isBefore ? "font-normal text-muted max-sm:hidden print:table-cell" : ""}`}><Money amount={amount} /></td>;
}
