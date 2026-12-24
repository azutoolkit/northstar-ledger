"use client";

import Link from "next/link";
import { type Ref, useMemo, useState } from "react";
import { TODAY } from "@/data/clock";
import { accountOf } from "@/ledger/accounts";
import { type Bill, type BillStatus, type Books, amountDue, billStatus, findById, personName, vendorName } from "@/ledger/books";
import { sumBy } from "@/ledger/money";
import { useActions } from "@/features/command/actions";
import { Facts, Section } from "@/features/shared/facts";
import { dueLabel, longDate, shortDate } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { cx } from "@/ui/cx";
import { Segmented } from "@/ui/field";
import { Drawer, DrawerLayout } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";

type Filter = "unpaid" | "paid" | "all";

const FILTERS = [
  { value: "unpaid", label: "Unpaid" },
  { value: "paid", label: "Paid" },
  { value: "all", label: "All" },
] as const satisfies readonly { value: Filter; label: string }[];

const isUnpaid = (bill: Bill): boolean => amountDue(bill) > 0;
const matches = (bill: Bill, filter: Filter): boolean =>
  filter === "all" || (filter === "unpaid" ? isUnpaid(bill) : billStatus(bill, TODAY) === "Paid");

export function BillsScreen() {
  const [filter, setFilter] = useState<Filter>("unpaid");
  return (
    <Page title="Bills" aside={<Segmented label="Show bills" value={filter} options={FILTERS} onChange={setFilter} />}>
      {(books) => <Bills books={books} filter={filter} />}
    </Page>
  );
}

function Bills({ books, filter }: { readonly books: Books; readonly filter: Filter }) {
  const { id: openId, open, close } = useOpenItem("bill");
  const bills = useMemo(
    () =>
      books.bills
        .filter((bill) => matches(bill, filter))
        // Unpaid: what is due first. Otherwise: what is newest.
        .toSorted((a, b) => (filter === "unpaid" ? a.dueDate.localeCompare(b.dueDate) : b.billDate.localeCompare(a.billDate))),
    [books.bills, filter],
  );
  const ids = useMemo(() => bills.map((bill) => bill.id), [bills]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);

  return (
    <>
      {filter === "unpaid" && bills.length > 0 && (
        <div className="mb-8 px-3">
          <Money amount={sumBy(bills, amountDue)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">Owed to vendors</p>
        </div>
      )}
      {bills.length === 0 ? (
        <EmptyState title="No bills here">{filter === "unpaid" ? "Everything has been paid." : "Bills appear once they are approved in the queue."}</EmptyState>
      ) : (
        <ul>
          {bills.map((bill) => (
            <li key={bill.id} className="border-b last:border-b-0">
              <BillRow
                ref={register(bill.id)}
                bill={bill}
                vendor={vendorName(books, bill.vendorId)}
                isOpen={openId === bill.id}
                onOpen={() => open(bill.id)}
                onFocus={() => remember(bill.id)}
              />
            </li>
          ))}
        </ul>
      )}
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        <BillDetails books={books} bill={openId ? findById(books.bills, openId) : undefined} />
      </Drawer>
    </>
  );
}

function StatusText({ bill }: { readonly bill: Bill }) {
  const status: BillStatus = billStatus(bill, TODAY);
  return (
    <span className={status === "Overdue" ? "text-stop" : "text-muted"}>
      {status === "Paid" || status === "Void" ? status : status === "Partly paid" ? `Partly paid, ${dueLabel(bill.dueDate).toLowerCase()}` : dueLabel(bill.dueDate)}
    </span>
  );
}

interface BillRowProps {
  readonly ref: Ref<HTMLButtonElement>;
  readonly bill: Bill;
  readonly vendor: string;
  readonly isOpen: boolean;
  readonly onOpen: () => void;
  readonly onFocus: () => void;
}

function BillRow({ ref, bill, vendor, isOpen, onOpen, onFocus }: BillRowProps) {
  return (
    <button
      ref={ref}
      type="button"
      onClick={onOpen}
      onFocus={onFocus}
      className={cx(
        "grid w-full grid-cols-[1fr_auto] items-center gap-x-6 rounded-lg px-3 py-3 text-left transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover active:bg-selected",
        isOpen && "bg-selected",
      )}
    >
      <span className="min-w-0">
        <span className={cx("block truncate font-medium", bill.voided && "text-muted line-through")}>{vendor}</span>
        <span className="mt-0.5 block truncate text-muted">Bill {bill.number}</span>
      </span>
      <span className="text-right">
        <Money amount={isUnpaid(bill) ? amountDue(bill) : bill.amount} className={cx("block text-base font-medium", bill.voided && "text-muted line-through")} />
        <span className="mt-0.5 block">
          <StatusText bill={bill} />
        </span>
      </span>
    </button>
  );
}

const linkStyle = "underline decoration-line-strong underline-offset-4 hover:decoration-current";

function BillDetails({ books, bill }: { readonly books: Books; readonly bill: Bill | undefined }) {
  if (!bill) {
    return (
      <DrawerLayout title="Not found">
        <EmptyState title="This bill does not exist">The link may come from other sample data.</EmptyState>
      </DrawerLayout>
    );
  }
  const history = books.journal.filter((entry) => entry.source.id === bill.id);
  return (
    <DrawerLayout title={vendorName(books, bill.vendorId)} subtitle={`Bill ${bill.number}`}>
      <div className="mt-2 mb-6">
        <Money amount={bill.amount} className="text-figure font-medium" />
        <p className="mt-1">
          <StatusText bill={bill} />
        </p>
      </div>
      <Facts
        items={[
          ["Bill date", longDate(bill.billDate)],
          ["Due date", longDate(bill.dueDate)],
          ["Account", accountOf(bill.account).name],
          ["Paid", <Money key="paid" amount={bill.paid} />],
          ["Still owed", <Money key="due" amount={amountDue(bill)} />],
          ...(bill.proposalId && !bill.voided
            ? ([["Decision", <Link key="proposal" href={`/?proposal=${bill.proposalId}`} className={linkStyle}>See how it was approved</Link>]] as const)
            : []),
        ]}
      />
      <Section title="History">
        <ol className="space-y-3">
          {history.map((entry) => (
            <li key={entry.id} className="grid grid-cols-[3.25rem_1fr] gap-x-3">
              <time dateTime={entry.postingDate} className="text-muted">{shortDate(entry.postingDate)}</time>
              <span>
                <Link href={`/ledger?entry=${entry.id}`} className={linkStyle}>
                  {entry.description}
                </Link>
                <span className="block text-muted">Entry {entry.number}, by {personName(books, entry.actorId)}</span>
              </span>
            </li>
          ))}
        </ol>
      </Section>
    </DrawerLayout>
  );
}
