"use client";

import { Download, Printer } from "lucide-react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { today } from "@/data/clock";
import { ON_SERVER, useSession } from "@/data/session";
import { useVendorTotals } from "@/data/use-vendor-totals";
import { BUTTON_LINK } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import type { Books } from "@/ledger/books";
import { formatMoney } from "@/ledger/money";
import { type FormReport, type VendorTotals, formReport, formsCsv } from "@/ledger/vendor-tax";
import { Button, IconButton } from "@/ui/button";
import { Field } from "@/ui/field";
import { saveFile } from "@/ui/save-file";
import { Modal } from "@/ui/sheet";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { FullFile } from "./full-file";
import { TakenFiles } from "./taken-files";
import { TaxRows } from "./tax-rows";

const thisYear = (): number => Number(today().slice(0, 4));
/** Until April the forms people work on are those of the year before. */
const usualYear = (): number => (Number(today().slice(5, 7)) <= 3 ? thisYear() - 1 : thisYear());

/** The year is in the address, so a link or a bookmark opens the same report. */
export function TaxScreen() {
  const asked = Number(useSearchParams().get("year"));
  return (
    <Page title="1099" aside={<Link href="/reports" className={BUTTON_LINK}>Statements</Link>}>
      {(books) => {
        const first = Number((books.periods[0]?.start ?? today()).slice(0, 4));
        const years = Array.from({ length: thisYear() - first + 1 }, (_, back) => thisYear() - back);
        const year = [asked, usualYear()].find((one) => years.includes(one)) ?? thisYear();
        return <Report books={books} years={years} year={year} />;
      }}
    </Page>
  );
}

function Report({ books, years, year }: { readonly books: Books; readonly years: readonly number[]; readonly year: number }) {
  const router = useRouter();
  const { totals, isFailed, reload } = useVendorTotals(year);
  return (
    <>
      <div className="w-32 px-3 print:hidden">
        <Field label="Year">
          {(control) => (
            <select {...control} value={year} onChange={(event) => router.replace(`/reports/1099?year=${event.target.value}`, { scroll: false })}>
              {years.map((one) => <option key={one} value={one}>{one}</option>)}
            </select>
          )}
        </Field>
      </div>
      {totals ? (
        // While another year is on its way, this still shows the one before, under its own name.
        <Forms key={totals.year} books={books} totals={totals} />
      ) : isFailed ? (
        <EmptyState title="The report could not be loaded" action={<Button onClick={reload}>Try again</Button>}>Check your connection, then try again.</EmptyState>
      ) : (
        <SkeletonRows label="Loading the report" />
      )}
    </>
  );
}

function Forms({ books, totals }: { readonly books: Books; readonly totals: VendorTotals }) {
  const { year } = totals;
  const { actor, sample } = useSession();
  // Nobody in a sample company has a password to give.
  const mayTakeNumbers = ON_SERVER && !sample && actor.access === "OWNER";
  const report = formReport(books.vendors, totals);
  const due = report.marked.filter(({ reaches }) => reaches);
  const below = report.marked.filter(({ reaches }) => !reaches);
  const incomplete = due.filter(({ missing }) => missing.length > 0).length;
  return (
    <>
      <div className="mt-8 flex flex-wrap items-end justify-between gap-x-6 gap-y-3 px-3">
        <div className="min-w-0 flex-1 basis-72">
          <p className="hidden text-base font-semibold print:block">{books.company}</p>
          <h2 className="text-base font-medium">Paid in {year}{year === thisYear() && ", so far"}</h2>
          <LimitNote year={year} limit={report.limit} />
        </div>
        <Downloads year={year} report={report} mayHaveFull={mayTakeNumbers && due.length > 0} />
      </div>
      {report.toCheck.length > 0 && (
        <TaxRows
          title="Check these" year={year} rows={report.toCheck}
          note="They were paid for rent, services or something of your own, or for bills from before these books, and nobody has said whether they get a form. Say so on their page."
        />
      )}
      {report.marked.length === 0 ? (
        <EmptyState title="Nobody is marked for a 1099">On a vendor’s page, say who gets one and for what.</EmptyState>
      ) : (
        <>
          <TaxRows
            title="Get a form" year={year} rows={due} none={`No marked vendor has reached the limit in ${year}.`}
            note={incomplete > 0 ? `${incomplete === 1 ? "One of them misses something" : `${incomplete} of them miss something`} the form needs.` : undefined}
          />
          {below.length > 0 && <TaxRows title="Below the limit" year={year} rows={below} />}
        </>
      )}
      {mayTakeNumbers && <TakenFiles books={books} />}
      <section className="mt-12 max-w-prose px-3 text-pretty text-muted">
        <h2 className="mb-2 font-medium text-ink">What this cannot know</h2>
        <ul className="list-disc space-y-1.5 pl-4">
          <li>Payments made before these books began. Add them yourself in the first year.</li>
          <li>Money that left the bank straight to an account, without a bill.</li>
          <li>The right year of a payment that was only written down once its month was locked. It counts on the day it was written down.</li>
          <li>Undecided vendors who were paid for something else only, such as equipment. Check these asks about the usual accounts.</li>
          <li>Payments for medical or health care. They belong in a box of their own on the 1099-MISC, so leave those vendors out here and tell your accountant.</li>
          <li>Which part was rent and which was services, when a vendor was paid for both. They have one form here.</li>
          <li>Which part of a bill was for goods. A form is about the services, with the parts that belong to them.</li>
        </ul>
        <p className="mt-3">Nothing is sent to the IRS from here. Credits are left out because they are no payments, and so is every payment that came back.</p>
      </section>
    </>
  );
}

function LimitNote({ year, limit: { amount, isKnown } }: { readonly year: number; readonly limit: FormReport["limit"] }) {
  return isKnown ? (
    <p className="text-pretty text-muted">A vendor gets a form from {formatMoney(amount)} in {year}, not counting what was paid by card, or by PayPal for goods and services.</p>
  ) : (
    <p className="text-pretty text-stop">The limit of {year} was not known when this was written. {formatMoney(amount)} is the last known one: check it with the IRS.</p>
  );
}

function Downloads({ year, report, mayHaveFull }: { readonly year: number; readonly report: FormReport; readonly mayHaveFull: boolean }) {
  const [isAsking, setAsking] = useState(false);
  const download = () => saveFile(new Blob(["\uFEFF", formsCsv(year, report.marked)], { type: "text/csv;charset=utf-8" }), `1099-${year}.csv`);
  return (
    <div className="flex items-center gap-1 print:hidden">
      {mayHaveFull && <Button onClick={() => setAsking(true)}>File with full tax numbers</Button>}
      {report.marked.length > 0 && <IconButton label="Download as a spreadsheet" onClick={download}><Download className="size-4" /></IconButton>}
      <IconButton label="Print or save as PDF" onClick={() => window.print()}><Printer className="size-4" /></IconButton>
      <Modal title={`1099 list of ${year} with full tax numbers`} open={isAsking} onClose={() => setAsking(false)}>
        <FullFile year={year} onDone={() => setAsking(false)} />
      </Modal>
    </div>
  );
}
