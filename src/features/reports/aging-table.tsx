import { ChevronRight } from "lucide-react";
import Link from "next/link";
import { useState } from "react";
import { shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { type AgedAmounts, type AgedDocument, type AgedParty, type Aging, BUCKETS, amountsOf, bucketOf, unexplained } from "@/ledger/aging";
import { type IsoDate, daysBetween } from "@/ledger/calendar";
import { type Cents, ZERO, sumBy } from "@/ledger/money";
import { cx } from "@/ui/cx";

const ADDRESSES = { invoice: "/invoices?invoice=", bill: "/bills?bill=", credit: "/bills?credit=" } as const satisfies Record<AgedDocument["kind"], string>;
const NAMES = { invoice: "Invoice", bill: "Bill", credit: "Credit" } as const satisfies Record<AgedDocument["kind"], string>;

/** A phone has room for a name, what is left and what is late of it. The columns come with the space. */
const WIDE = "hidden @2xl:table-cell print:table-cell";
const NARROW = "block text-muted font-normal text-sm @2xl:hidden print:hidden";
const CELL = "px-2 whitespace-nowrap last:pr-3";

/** Who owed what, a row for each. One opens to what it is made of. */
export function AgingTable({ aging, parties }: { readonly aging: Aging; readonly parties: readonly AgedParty[] }) {
  const [open, setOpen] = useState<ReadonlySet<string>>(() => new Set());
  const toggle = (id: string) =>
    setOpen((before) => {
      const next = new Set(before);
      if (!next.delete(id)) next.add(id);
      return next;
    });
  const totals = amountsOf(aging.documents, aging.on);
  const hasCredits = parties.some(({ documents }) => documents.some(({ kind }) => kind === "credit"));
  const rest = unexplained(aging);
  return (
    <div className="@container mt-6">
      <table className="w-full text-right">
        <thead className="align-bottom text-muted">
          <tr className="border-b">
            <th scope="col" className="px-3 py-2 text-left font-normal">{aging.side === "receivables" ? "Customer" : "Vendor"}</th>
            {BUCKETS.map((bucket) => <th key={bucket} scope="col" className={`${CELL} ${WIDE} py-2 font-normal`}>{bucket}</th>)}
            {hasCredits && <th scope="col" className={`${CELL} ${WIDE} py-2 font-normal`}>Credits</th>}
            <th scope="col" className={`${CELL} py-2 font-normal`}>Total</th>
          </tr>
        </thead>
        {parties.map((party) => (
          <Party key={party.id} party={party} on={aging.on} hasCredits={hasCredits} isOpen={open.has(party.id)} onToggle={() => toggle(party.id)} />
        ))}
        <tbody>
          {rest !== 0 && (
            <tr>
              <th scope="row" className="px-3 py-2 text-left font-normal">Undone since<span className="block text-muted">A match in the bank that was taken back later</span></th>
              <Amounts amounts={{ buckets: BUCKETS.map(() => null), credits: null, total: rest }} hasCredits={hasCredits} />
            </tr>
          )}
          <tr className="border-y-2 border-line-strong text-base font-semibold">
            <th scope="row" className="px-3 py-3 text-left font-semibold">Total</th>
            <Amounts amounts={{ ...totals, total: aging.balance }} hasCredits={hasCredits} />
          </tr>
        </tbody>
      </table>
    </div>
  );
}

interface PartyProps {
  readonly party: AgedParty;
  readonly on: IsoDate;
  readonly hasCredits: boolean;
  readonly isOpen: boolean;
  readonly onToggle: () => void;
}

function Party({ party, on, hasCredits, isOpen, onToggle }: PartyProps) {
  return (
    <tbody className="border-b">
      <tr>
        <th scope="row" className="py-1 text-left font-medium">
          <button type="button" aria-expanded={isOpen} onClick={onToggle} className="flex w-full items-center gap-1.5 rounded-lg px-3 py-1.5 text-left transition hover:bg-selected">
            <ChevronRight aria-hidden className={cx("size-4 shrink-0 text-muted transition-transform print:hidden", isOpen && "rotate-90")} />
            <span className="min-w-0 break-words">{party.name}</span>
          </button>
        </th>
        <Amounts amounts={party} hasCredits={hasCredits} />
      </tr>
      {isOpen && party.documents.map((document) => <Document key={document.id} document={document} on={on} hasCredits={hasCredits} />)}
    </tbody>
  );
}

function Document({ document, on, hasCredits }: { readonly document: AgedDocument; readonly on: IsoDate; readonly hasCredits: boolean }) {
  const { kind, id, number, dueDate, left } = document;
  const bucket = bucketOf(document, on);
  const late = daysBetween(dueDate, on);
  const when = bucket === null ? `Dated ${shortDate(dueDate)}` : late > 0 ? `${late} ${late === 1 ? "day" : "days"} late` : `Due ${shortDate(dueDate)}`;
  return (
    <tr className="text-muted">
      <th scope="row" className="py-1.5 pr-3 pl-8.5 text-left font-normal">
        <Link href={`${ADDRESSES[kind]}${encodeURIComponent(id)}`} className={`${linkStyle} text-ink print:no-underline`}>{NAMES[kind]} {number}</Link>
        <span className="block">{when}</span>
      </th>
      <Amounts amounts={{ buckets: BUCKETS.map((_, index) => (index === bucket ? left : null)), credits: bucket === null ? left : null, total: left }} hasCredits={hasCredits} />
    </tr>
  );
}

/** A column that has nothing to do with the row stays empty. */
type SomeAmounts = { readonly [Part in keyof AgedAmounts]: Part extends "buckets" ? readonly (Cents | null)[] : Part extends "credits" ? Cents | null : Cents };

function Amounts({ amounts: { buckets, credits, total }, hasCredits }: { readonly amounts: SomeAmounts; readonly hasCredits: boolean }) {
  const late = sumBy(buckets.slice(1), (amount) => amount ?? ZERO);
  const shown = (amount: Cents | null) => (amount ? <Money amount={amount} /> : null);
  return (
    <>
      {BUCKETS.map((bucket, index) => <td key={bucket} className={`${CELL} ${WIDE}`}>{shown(buckets[index] ?? null)}</td>)}
      {hasCredits && <td className={`${CELL} ${WIDE}`}>{shown(credits)}</td>}
      <td className={`${CELL} py-1`}>
        <Money amount={total} />
        {late !== 0 && <span className={NARROW}><Money amount={late} /> late</span>}
      </td>
    </>
  );
}
