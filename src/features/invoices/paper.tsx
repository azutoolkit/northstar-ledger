import type { ReactNode } from "react";
import { itemTotal } from "@/ledger/invoices";
import { type Cents, cents, formatMoney } from "@/ledger/money";
import { type Paper, REQUEST_NOTE, paperTitle, standing } from "@/ledger/paper";
import { longDate } from "@/features/shared/format";
import { cx } from "@/ui/cx";
import { percent } from "./describe";

interface InvoicePaperProps {
  readonly paper: Paper;
  readonly logo?: string | undefined;
}

/** An invoice or a deposit request as its customer sees it, always on white paper. The PDF shows the same (`server/src/pdfs/invoice_pdf.cr`). */
export function InvoicePaper({ paper, logo }: InvoicePaperProps) {
  return (
    <article
      aria-label={paperTitle(paper)}
      style={{ borderTopColor: paper.color }}
      className="paper @container w-full overflow-hidden rounded-xl border border-t-6 bg-surface text-ink print:rounded-none print:border-x-0 print:border-b-0"
    >
      <div className="p-6 @lg:p-10">
        <header className="flex flex-col-reverse gap-6 @lg:flex-row @lg:justify-between">
          <div className="min-w-0">
            {/* The company's name is right below it. */}
            {/* eslint-disable-next-line @next/next/no-img-element -- a small picture that is already the right size */}
            {logo && <img src={logo} alt="" className="mb-4 max-h-16 max-w-52 object-contain object-left" />}
            <p className={cx("font-semibold wrap-anywhere", !logo && "text-lg tracking-tight")}>{paper.company}</p>
            {paper.address && <p className="whitespace-pre-line wrap-anywhere text-muted">{paper.address}</p>}
          </div>
          <h2 style={{ color: paper.color }} className="text-title font-semibold wrap-anywhere @lg:text-right">{paperTitle(paper)}</h2>
        </header>

        <div className="mt-8 grid gap-6 @lg:grid-cols-2">
          <div className="min-w-0">
            <p className="text-muted">{paper.request ? "For" : "Billed to"}</p>
            <p className="mt-1 font-semibold wrap-anywhere">{paper.customer}</p>
            {paper.customerAddress && <p className="whitespace-pre-line wrap-anywhere text-muted">{paper.customerAddress}</p>}
          </div>
          <dl>
            <Pair name={paper.request ? "Date" : "Invoice date"}>{longDate(paper.issueDate)}</Pair>
            <Pair name={paper.request ? "Pay by" : "Due date"}>{longDate(paper.dueDate)}</Pair>
            {paper.due > 0 ? (
              <div className="mt-3 flex items-baseline justify-between gap-4 font-semibold">
                <dt>{standing(paper)}</dt>
                <dd className="text-xl tracking-tight tabular-nums">${formatMoney(paper.due)}</dd>
              </div>
            ) : (
              <div className="mt-3 font-semibold">
                <dt className="sr-only">Status</dt>
                <dd>{standing(paper)}</dd>
              </div>
            )}
          </dl>
        </div>

        <table className="mt-8 w-full tabular-nums">
          <caption className="sr-only">{paper.request ? "What it is for" : "What was billed"}</caption>
          <thead className="text-xs text-muted">
            <tr className="border-b">
              <th scope="col" className="py-2 pr-4 text-left font-normal">Item</th>
              <th scope="col" className="hidden py-2 pl-4 text-right font-normal @lg:table-cell">Quantity</th>
              <th scope="col" className="hidden py-2 pl-4 text-right font-normal @lg:table-cell">Price</th>
              <th scope="col" className="py-2 pl-4 text-right font-normal">Amount</th>
            </tr>
          </thead>
          <tbody>
            {paper.items.map((item, index) => (
              <tr key={index} className="break-inside-avoid border-b align-top">
                <th scope="row" className="py-3 pr-4 text-left font-normal wrap-anywhere">
                  {item.description}
                  <span className="block text-muted @lg:hidden">{item.quantity.toLocaleString("en-US")} × {formatMoney(item.unitPrice)}</span>
                </th>
                <td className="hidden py-3 pl-4 text-right @lg:table-cell">{item.quantity.toLocaleString("en-US")}</td>
                <td className="hidden py-3 pl-4 text-right @lg:table-cell">{formatMoney(item.unitPrice)}</td>
                <td className="py-3 pl-4 text-right">{formatMoney(itemTotal(item))}</td>
              </tr>
            ))}
          </tbody>
        </table>

        <Totals paper={paper} />

        {paper.request && paper.due > 0 && <p className="mt-8 text-pretty text-muted">{REQUEST_NOTE}</p>}

        {paper.instructions && paper.due > 0 && (
          <section style={{ borderLeftColor: paper.color }} className="mt-10 break-inside-avoid border-l-3 pl-4">
            <h3 className="text-muted">How to pay</h3>
            <p className="mt-1 whitespace-pre-line wrap-anywhere">{paper.instructions}</p>
          </section>
        )}
      </div>
    </article>
  );
}

function Pair({ name, isStrong = false, children }: { readonly name: string; readonly isStrong?: boolean; readonly children: ReactNode }) {
  return (
    <div className={cx("flex justify-between gap-4 py-0.5", isStrong && "font-semibold")}>
      <dt className={cx(!isStrong && "text-muted")}>{name}</dt>
      <dd className="text-right">{children}</dd>
    </div>
  );
}

function Totals({ paper }: { readonly paper: Paper }) {
  const rows: readonly { readonly name: string; readonly amount: Cents; readonly isStrong?: boolean }[] = [
    ...(paper.tax > 0
      ? [
          { name: "Subtotal", amount: paper.subtotal },
          { name: `Sales tax, ${percent(paper.taxBps)}`, amount: paper.tax },
        ]
      : []),
    { name: "Total in US dollars", amount: paper.total, isStrong: true },
    ...(paper.paid > 0 ? [{ name: "Paid", amount: cents(-paper.paid) }] : []),
    ...(paper.deposited ? [{ name: "Deposit", amount: cents(-paper.deposited) }] : []),
    ...(paper.credited > 0 ? [{ name: "Credited", amount: cents(-paper.credited) }] : []),
    ...(paper.due > 0 && paper.due < paper.total ? [{ name: "Amount due", amount: paper.due, isStrong: true }] : []),
  ];
  return (
    <dl className="mt-4 ml-auto break-inside-avoid tabular-nums @lg:w-1/2 @lg:pl-3">
      {rows.map(({ name, amount, isStrong }) => (
        <Pair key={name} name={name} isStrong={isStrong ?? false}>{formatMoney(amount)}</Pair>
      ))}
    </dl>
  );
}
