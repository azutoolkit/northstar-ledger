"use client";

import { Check } from "lucide-react";
import Link from "next/link";
import { type ReactNode, useMemo } from "react";
import { now, today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useActivity } from "@/data/use-activity";
import { useSalesDocuments } from "@/data/use-sales-documents";
import { Switches } from "@/features/settings/policy-settings";
import { compactMoney, fullMonth, plural } from "@/features/shared/format";
import { EmptyBooks, useMayBeginBooks } from "@/features/shared/empty-books";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { WorkRow } from "@/features/shared/work-row";
import { type MonthActivity, resultOf, revenueOf, spendingOf } from "@/ledger/activity";
import { cashBalance, unmatchedLines } from "@/ledger/bank";
import { type Books, amountDue } from "@/ledger/books";
import { addDays, monthName } from "@/ledger/calendar";
import { cashAhead } from "@/ledger/forecast";
import { invoiceDue } from "@/ledger/invoices";
import { type Cents, formatMoney, subtract, sumBy } from "@/ledger/money";
import { creditLeft } from "@/ledger/vendor-credits";
import { Button } from "@/ui/button";
import { EmptyState, Skeleton, SkeletonRows } from "@/ui/states";
import { concernsOf } from "./attention";
import { CashChart } from "./cash-chart";
import { MonthChart } from "./month-chart";
import { Spending } from "./spending";

export function OverviewScreen() {
  return <Page title="Overview">{(books) => <Overview books={books} />}</Page>;
}

function Overview({ books }: { readonly books: Books }) {
  const { actor } = useSession();
  const { months, isFailed, reload } = useActivity();
  const { documents } = useSalesDocuments();
  const day = today();
  const ahead = useMemo(() => cashAhead(books, day), [books, day]);
  const concerns = useMemo(() => concernsOf(books, ahead, actor.id, day, documents), [books, ahead, actor.id, day, documents]);
  if (useMayBeginBooks(books) && concerns.length === 0) {
    return (
      <>
        <EmptyBooks />
        <Running books={books} isOwner />
      </>
    );
  }
  return (
    <div className="space-y-12">
      <Figures books={books} month={months?.at(-1)} isFailed={isFailed} />
      <Group title="Needs attention">
        <ul>
          {concerns.map((concern) => (
            <WorkRow key={concern.title} {...concern} />
          ))}
          {concerns.length === 0 && (
            <li className="flex items-start gap-3 px-3 py-3 text-muted">
              <Check aria-hidden className="mt-0.5 size-4 shrink-0 text-accent" />
              Nothing. The ledger agrees with its documents, and no work is waiting.
            </li>
          )}
        </ul>
      </Group>
      <CashChart ahead={ahead} />
      {months ? <Activity months={months} /> : isFailed ? (
        <EmptyState title="The months could not be loaded" action={<Button onClick={reload}>Try again</Button>}>
          Check your connection, then try again.
        </EmptyState>
      ) : <SkeletonRows label="Loading the months" />}
      <Running books={books} isOwner={actor.access === "OWNER"} />
    </div>
  );
}

interface FigureProps {
  readonly label: string;
  readonly amount: Cents | undefined;
  readonly detail: ReactNode;
  readonly href: string;
}

function Figure({ label, amount, detail, href }: FigureProps) {
  return (
    <li>
      <Link href={href} className="block h-full rounded-lg px-3 py-2.5 transition hover:bg-hover active:bg-selected">
        <span className="block text-muted">{label}</span>
        {amount === undefined ? <Skeleton className="my-2 w-24" /> : <Money amount={amount} className="my-0.5 block text-xl font-medium" />}
        <span className="block text-muted">{detail}</span>
      </Link>
    </li>
  );
}

const DAYS_SOON = 7;

function Figures({ books, month, isFailed }: { readonly books: Books; readonly month: MonthActivity | undefined; readonly isFailed: boolean }) {
  const day = today();
  const bills = books.bills.filter((bill) => amountDue(bill) > 0);
  const lateInvoices = sumBy(books.invoices.filter(({ dueDate }) => dueDate < day), invoiceDue);
  const lateBills = sumBy(bills.filter(({ dueDate }) => dueDate < day), amountDue);
  const soon = sumBy(bills.filter(({ dueDate }) => dueDate <= addDays(day, DAYS_SOON)), amountDue);
  return (
    <ul className="grid grid-cols-2 gap-y-3 max-[22.5rem]:grid-cols-1 lg:grid-cols-4">
      <Figure label="Cash" amount={cashBalance(books)} detail={`${formatMoney(books.bankBalance)} at the bank`} href="/bank" />
      <Figure label="Customers owe" amount={sumBy(books.invoices, invoiceDue)} detail={lateInvoices > 0 ? `${formatMoney(lateInvoices)} is late` : "Nothing is late"} href="/invoices" />
      <Figure
        label="You owe" amount={subtract(sumBy(bills, amountDue), sumBy(books.vendorCredits, creditLeft))} href="/bills"
        detail={lateBills > 0 ? `${formatMoney(lateBills)} is late` : `${formatMoney(soon)} due within a week`}
      />
      {!isFailed && (
        <Figure
          label={`Left over in ${fullMonth(day)}`} amount={month && resultOf(month)} href="/ledger"
          detail={month && `${compactMoney(revenueOf(month))} earned, ${compactMoney(spendingOf(month))} spent`}
        />
      )}
    </ul>
  );
}

function Activity({ months }: { readonly months: readonly MonthActivity[] }) {
  // A company that began last month has nothing to show before it.
  const first = months.findIndex(({ net }) => Object.keys(net).length > 0);
  const month = months.at(-1);
  const before = months.at(-2);
  if (first < 0 || !month || !before) return <EmptyState title="No revenue or spending yet">The months appear here with the first bill or invoice.</EmptyState>;
  return (
    <>
      <MonthChart months={months.slice(first)} />
      <Spending month={month} before={before} />
    </>
  );
}

const DAYS_AT_HAND = 2;

/** The controls: what happens without a person, what it did lately, and where it stops. */
function Running({ books, isOwner }: { readonly books: Books; readonly isOwner: boolean }) {
  const { policy, periods } = books;
  const since = Date.parse(now()) - DAYS_AT_HAND * 86_400_000;
  const posted = books.proposals.filter(({ status, decidedAt }) => status === "AUTO_APPLIED" && Date.parse(decidedAt ?? "") >= since).length;
  const unmatched = unmatchedLines(books).length;
  const locked = periods.findLast(({ status }) => status === "LOCKED");
  return (
    <Group title="Runs by itself">
      <Switches
        policy={policy}
        isOwner={isOwner}
        details={{
          autoPost: `Up to ${formatMoney(policy.autoLimit)}, with a score of ${policy.minConfidence} or more. ${posted === 0 ? "None" : plural(posted, "bill", "bills")} posted in the last two days.`,
          autoMatch: unmatched === 0 ? "When one payment explains a line. Every line is matched." : `When one payment explains a line. ${plural(unmatched, "line needs", "lines need")} a person.`,
          sendReminders: "To customers whose invoices are late, and to approvers about bills that wait.",
        }}
      />
      <p className="mt-3 px-3 text-pretty text-muted">
        Two people approve bills above {formatMoney(policy.dualApprovalAbove)}. {locked && `Nothing can be posted up to the end of ${monthName(locked.start)}. `}
        <Link href="/settings" className={`text-ink ${linkStyle}`}>See the limits</Link>
      </p>
    </Group>
  );
}
