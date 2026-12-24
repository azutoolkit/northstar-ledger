"use client";

import { Check, OctagonAlert } from "lucide-react";
import { type ReactNode, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { plural } from "@/features/shared/format";
import { WorkRow } from "@/features/shared/work-row";
import { type Books, vendorName } from "@/ledger/books";
import { type Period, daysBetween, monthName } from "@/ledger/calendar";
import { type OpenWork, disagreements, monthToClose, openWork } from "@/ledger/closing";
import { SERVICE_NAMES, movementLabel } from "@/ledger/payouts";
import { Button } from "@/ui/button";
import { EmptyState } from "@/ui/states";
import { useToasts } from "@/ui/toast";

export function CloseScreen() {
  return <Page title="Close">{(books) => <Close books={books} />}</Page>;
}

function Close({ books }: { readonly books: Books }) {
  const month = monthToClose(books.periods);
  const locked = books.periods.filter((period) => period.status === "LOCKED").toReversed();
  return (
    <>
      {month ? <Month key={month.start} books={books} month={month} /> : <EmptyState title="Every month is locked">New months open by themselves.</EmptyState>}
      {locked.length > 0 && (
        <section className="mt-12">
          <h2 className="mb-1 px-3 text-muted">Locked</h2>
          <ul>
            {locked.map(({ start }) => (
              <li key={start} className="border-b px-3 py-3 last:border-b-0">
                {monthName(start)}
              </li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

function ending({ end }: Period): string {
  const left = daysBetween(today(), end);
  if (left < 0) return "This month is over";
  return left === 0 ? "Ends today" : `Ends in ${left} ${left === 1 ? "day" : "days"}`;
}

function Month({ books, month }: { readonly books: Books; readonly month: Period }) {
  const work = useMemo(() => openWork(books, month, today()), [books, month]);
  return (
    <>
      <div className="mb-8 px-3">
        <h2 className="text-figure font-medium">{monthName(month.start)}</h2>
        <p className="mt-1 text-muted">{ending(month)}</p>
      </div>
      <Agreement books={books} />
      <ul>
        {checksFor(books, work).map((check) => (
          <CheckRow key={check.href + check.done} {...check} />
        ))}
      </ul>
      <Lock month={month} />
    </>
  );
}

interface Check {
  readonly done: string;
  readonly open: string;
  /** Who or what it is about, as far as one line can say. */
  readonly names: readonly string[];
  readonly count: number;
  readonly href: string;
}

function checksFor(books: Books, { bills, drafts, bankLines, slowPayments, slowPayouts, unexplained, missingBills }: OpenWork): readonly Check[] {
  return [
    { count: bills.length, done: "Every bill is decided", open: `${plural(bills.length, "bill waits", "bills wait")} for a decision`, names: [...new Set(bills.map((bill) => vendorName(books, bill.vendorId)))], href: "/" },
    { count: missingBills.length, done: "Every usual bill is here", open: `${plural(missingBills.length, "usual bill has", "usual bills have")} not come`, names: missingBills.map((vendor) => vendor.name), href: "/bills" },
    { count: drafts.length, done: "No invoice is left as a draft", open: `${plural(drafts.length, "invoice is", "invoices are")} still a draft`, names: [], href: "/invoices" },
    { count: bankLines.length, done: "Every bank line is matched", open: `${plural(bankLines.length, "bank line is", "bank lines are")} not matched`, names: bankLines.map((line) => line.description), href: "/bank" },
    { count: slowPayments.length, done: "No payment is late to reach the bank", open: `${plural(slowPayments.length, "payment has", "payments have")} been on the way for more than 5 days`, names: slowPayments.map((item) => item.name), href: "/bank?show=waiting" },
    ...(slowPayouts.length > 0
      ? [{ count: slowPayouts.length, done: "", open: `${plural(slowPayouts.length, "payout has", "payouts have")} not reached the bank for more than 5 days`, names: slowPayouts.map(({ service }) => SERVICE_NAMES[service]), href: "/bank?show=waiting" }]
      : []),
    ...(unexplained.length > 0
      ? [{ count: unexplained.length, done: "", open: `${plural(unexplained.length, "amount", "amounts")} at a payment service ${unexplained.length === 1 ? "needs" : "need"} an explanation`, names: unexplained.map((movement) => movementLabel(books, movement)), href: "/bank" }]
      : []),
  ];
}

function CheckRow({ count, done, open, names, href }: Check) {
  if (count === 0) {
    return (
      <li className="flex items-start gap-3 border-b px-3 py-3 text-muted last:border-b-0">
        <Check aria-hidden className="mt-0.5 size-4 shrink-0 text-accent" />
        {done}
      </li>
    );
  }
  return <WorkRow title={open} names={names} href={href} />;
}

/** The one finding that stops a lock, so it is said in full. */
function Agreement({ books }: { readonly books: Books }) {
  const found = useMemo(() => disagreements(books), [books]);
  if (found.length === 0) {
    return (
      <p className="flex items-start gap-3 border-b px-3 py-3 text-muted">
        <Check aria-hidden className="mt-0.5 size-4 shrink-0 text-accent" />
        The ledger agrees with its documents
      </p>
    );
  }
  return (
    <section className="mb-5 flex gap-3 rounded-xl bg-stop-wash p-4">
      <OctagonAlert aria-hidden className="mt-0.5 size-4 shrink-0 text-stop" />
      <div className="text-muted">
        <h3 className="mb-1 font-medium text-stop">The ledger and the documents disagree</h3>
        <ul>
          {found.map(({ account, ledger, documents }) => (
            <li key={account}>
              {account} is <Money amount={ledger} />, and its documents come to <Money amount={documents} />.
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

function Lock({ month }: { readonly month: Period }) {
  const { run, preview } = useLedger();
  const { show } = useToasts();
  const [isAsking, setIsAsking] = useState(false);
  const name = monthName(month.start);
  const command = { type: "lock_month", start: month.start } as const;
  const possible = preview(command);

  const lock = () => {
    const result = run(command);
    show(result.ok ? { text: `${name} is locked.` } : { text: result.error.message, tone: "problem" });
  };

  if (!possible.ok) return <Footer text={possible.error.message} button={<Button disabled>Lock {name}</Button>} />;
  if (!isAsking) return <Footer text="Nothing can be posted in it afterwards." button={<Button variant="primary" onClick={() => setIsAsking(true)}>Lock {name}</Button>} />;
  return (
    <Footer
      text="This cannot be undone. Corrections will go into a later month."
      button={
        <span className="flex gap-2">
          <Button onClick={() => setIsAsking(false)}>Keep open</Button>
          <Button variant="primary" autoFocus onClick={lock}>
            Lock for good
          </Button>
        </span>
      }
    />
  );
}

function Footer({ text, button }: { readonly text: string; readonly button: ReactNode }) {
  return (
    <div className="mt-6 flex flex-wrap items-center justify-between gap-x-6 gap-y-3 px-3">
      <p className="text-muted">{text}</p>
      {button}
    </div>
  );
}
