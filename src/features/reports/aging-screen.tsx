"use client";

import { Download, Printer } from "lucide-react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { today } from "@/data/clock";
import { useAging } from "@/data/use-aging";
import { longDate } from "@/features/shared/format";
import { BUTTON_LINK } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { accountName } from "@/ledger/accounts";
import { AGED_ACCOUNT, type Aging, type AgingSide, agingCsv, partiesOf, unexplained } from "@/ledger/aging";
import type { Books } from "@/ledger/books";
import { type IsoDate, addDays, isIsoDate, monthStart } from "@/ledger/calendar";
import { Button, IconButton } from "@/ui/button";
import { Field, Segmented } from "@/ui/field";
import { saveFile } from "@/ui/save-file";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { AgingTable } from "./aging-table";

const SIDES = [
  { value: "receivables", label: "Owed to you" },
  { value: "payables", label: "You owe" },
] as const satisfies readonly { readonly value: AgingSide; readonly label: string }[];

/** Which side and which day are in the address, so a link or a bookmark opens the same report. */
export function AgingScreen() {
  const asked = useSearchParams();
  const side: AgingSide = asked.get("side") === "payables" ? "payables" : "receivables";
  const day = asked.get("on") ?? "";
  // A day that has not come yet has nothing to show that today has not.
  const on = isIsoDate(day) && day < today() ? day : today();
  return <Page title="Aging" aside={<Link href="/reports" className={BUTTON_LINK}>Statements</Link>}>{(books) => <Report key={side} books={books} side={side} on={on} />}</Page>;
}

function Report({ books, side, on }: { readonly books: Books; readonly side: AgingSide; readonly on: IsoDate }) {
  const router = useRouter();
  const { aging, isFailed, reload } = useAging(side, on);
  const go = (next: { readonly side?: AgingSide; readonly on?: IsoDate }) => {
    const day = next.on ?? on;
    router.replace(`/reports/aging?${new URLSearchParams({ side: next.side ?? side, ...(day < today() ? { on: day } : {}) })}`, { scroll: false });
  };
  const monthEnd = addDays(monthStart(on), -1);
  return (
    <>
      <div className="flex flex-wrap items-end justify-between gap-x-6 gap-y-4 px-3 print:hidden">
        <Segmented label="Which side" value={side} options={SIDES} onChange={(next) => go({ side: next })} />
        <div className="flex items-end gap-2">
          <Field label="As of">
            {({ className, ...control }) => (
              <input {...control} type="date" required min="2000-01-01" max={today()} value={on} onChange={({ target: { value } }) => isIsoDate(value) && value >= "2000-01-01" && go({ on: value })} className={`${className} max-w-40`} />
            )}
          </Field>
          <Button onClick={() => go({ on: monthEnd })}>Month before</Button>
          {on < today() && <Button variant="ghost" onClick={() => go({ on: today() })}>Today</Button>}
        </div>
      </div>
      {aging ? (
        <Aged books={books} aging={aging} />
      ) : isFailed ? (
        <EmptyState title="The report could not be loaded" action={<Button onClick={reload}>Try again</Button>}>Check your connection, then try again.</EmptyState>
      ) : (
        <SkeletonRows label="Loading the report" />
      )}
    </>
  );
}

function Aged({ books, aging }: { readonly books: Books; readonly aging: Aging }) {
  const { side, on, balance } = aging;
  const parties = partiesOf(aging, side === "receivables" ? books.customers : books.vendors);
  const code = AGED_ACCOUNT[side];
  const account = { code, name: accountName(books.accounts, code) };
  const isFor = SIDES.find(({ value }) => value === side)?.label;
  const download = () => saveFile(new Blob(["\uFEFF", agingCsv(aging, parties)], { type: "text/csv;charset=utf-8" }), `${side}-${on}.csv`);
  return (
    <>
      <div className="mt-8 flex flex-wrap items-end justify-between gap-x-6 gap-y-3 px-3">
        <div>
          <p className="hidden text-base font-semibold print:block">{books.company}</p>
          <h2 className="text-base font-medium">{isFor} on {longDate(on)}</h2>
          <p className="text-muted">In US dollars, by days past the due date.</p>
        </div>
        <div className="flex items-center gap-1 print:hidden">
          <IconButton label="Download as a spreadsheet" onClick={download}><Download className="size-4" /></IconButton>
          <IconButton label="Print or save as PDF" onClick={() => window.print()}><Printer className="size-4" /></IconButton>
        </div>
      </div>
      {parties.length === 0 && unexplained(aging) === 0 ? (
        <EmptyState title={side === "receivables" ? "Nobody owed you anything" : "You owed nothing"}>On {longDate(on)}, every {side === "receivables" ? "invoice" : "bill"} was settled.</EmptyState>
      ) : (
        <>
          <AgingTable aging={aging} parties={parties} />
          <p className="mt-4 px-3 text-pretty text-muted">
            {account.name} held <Money amount={balance} /> in the books on this day, the same as the total here.
          </p>
        </>
      )}
    </>
  );
}
