"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { useHistory, useLedger, useOpened } from "@/data/use-ledger";
import { type Bill, type Books, amountDue, findById, vendorName } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { sumBy } from "@/ledger/money";
import { useActions } from "@/features/command/actions";
import { PayBills } from "@/features/payments/pay-bills";
import { DocumentRow } from "@/features/shared/document-row";
import { BUTTON_LINK } from "@/features/shared/link-style";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { More } from "@/features/shared/more";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Button } from "@/ui/button";
import { Segmented } from "@/ui/field";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { BillDetails, BillStatusText } from "./bill-details";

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
  const { mayChange } = useLedger();
  const item = useOpenItem("bill", "pay");
  return (
    <Page
      title="Bills"
      aside={
        <div className="flex flex-wrap items-center gap-2">
          <Segmented label="Show bills" value={filter} options={FILTERS} onChange={setFilter} />
          <Link href="/payments" className={BUTTON_LINK}>Payments</Link>
          {mayChange && <Button onClick={() => item.open("bills", "pay")}>Pay bills</Button>}
        </div>
      }
    >
      {(books) => <Bills books={books} filter={filter} item={item} mayPay={mayChange} />}
    </Page>
  );
}

interface BillsProps {
  readonly books: Books;
  readonly filter: Filter;
  readonly item: ReturnType<typeof useOpenItem<"bill" | "pay">>;
  readonly mayPay: boolean;
}

function Bills({ books, filter, item: { name, id, open, close }, mayPay }: BillsProps) {
  const openId = name === "bill" ? id : null;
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
                status={<BillStatusText bill={bill} />}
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
      <Drawer open={openId !== null || (name === "pay" && mayPay)} onClose={close} onClosed={restore}>
        {name === "pay" && id ? <PayBills key={id} books={books} first={id} /> : bill ? <BillDetails key={`${bill.id}-${bill.revision}`} books={books} bill={bill} /> : <Missing state={state} title="This bill does not exist" />}
      </Drawer>
    </>
  );
}
