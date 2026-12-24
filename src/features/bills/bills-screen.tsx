"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useHistory, useOpened } from "@/data/use-ledger";
import { accountOf } from "@/ledger/accounts";
import { type Bill, type BillStatus, type Books, amountDue, billStatus, findById, vendorName } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { entriesOf } from "@/ledger/journal";
import { sumBy } from "@/ledger/money";
import { useActions } from "@/features/command/actions";
import { DocumentRow } from "@/features/shared/document-row";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { dueLabel, longDate, partlyPaidLabel } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { More } from "@/features/shared/more";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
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

/** What is unpaid is always at hand, and shown by when it is due. The rest goes back for ever, newest first. */
const HISTORY = {
  unpaid: null,
  paid: { list: "bills", show: "paid" },
  all: { list: "bills", show: "all" },
} as const satisfies Record<Filter, History | null>;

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
  const past = useHistory(HISTORY[filter]);
  const bills = useMemo(() => {
    const history = HISTORY[filter];
    if (!history) return books.bills.filter(isUnpaid).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
    return past.hasArrived ? rowsOf(books, history, past.end) : [];
  }, [books, filter, past.hasArrived, past.end]);
  const state = useOpened("bills", openId);
  const bill = openId ? findById(books.bills, openId) : undefined;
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
      {!past.hasArrived ? null : bills.length === 0 ? (
        <EmptyState title="No bills here">{filter === "unpaid" ? "Everything has been paid." : "Bills appear once they are approved in the queue."}</EmptyState>
      ) : (
        <ul>
          {bills.map((bill) => (
            <li key={bill.id} className="border-b last:border-b-0">
              <DocumentRow
                ref={register(bill.id)}
                title={vendorName(books, bill.vendorId)}
                detail={`Bill ${bill.number}`}
                amount={isUnpaid(bill) ? amountDue(bill) : bill.amount}
                status={<StatusText bill={bill} />}
                voided={bill.voided}
                isOpen={openId === bill.id}
                onOpen={() => open(bill.id)}
                onFocus={() => remember(bill.id)}
              />
            </li>
          ))}
        </ul>
      )}
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {bill ? <BillDetails books={books} bill={bill} /> : <Missing state={state} title="This bill does not exist" />}
      </Drawer>
    </>
  );
}

function StatusText({ bill }: { readonly bill: Bill }) {
  const status: BillStatus = billStatus(bill, today());
  return (
    <span className={status === "Overdue" ? "text-stop" : "text-muted"}>
      {status === "Paid" || status === "Void" ? status : status === "Partly paid" ? partlyPaidLabel(bill.dueDate) : dueLabel(bill.dueDate)}
    </span>
  );
}

function BillDetails({ books, bill }: { readonly books: Books; readonly bill: Bill }) {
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
      <EntryHistory
        books={books}
        entries={entriesOf(books.journal, bill.id)}
        action={(entry) => {
          const lineId = books.billPayments.find((payment) => payment.entryId === entry.id)?.bankLineId;
          return lineId && <Link href={`/bank?line=${lineId}`} className={linkStyle}>In the bank</Link>;
        }}
      />
    </DrawerLayout>
  );
}
