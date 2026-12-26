"use client";

import Link from "next/link";
import { useCallback, useMemo, useState } from "react";
import { useHistory, useLedger, useOpened } from "@/data/use-ledger";
import { type Bill, type Books, amountDue, findById, vendorName } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { subtract, sumBy } from "@/ledger/money";
import { creditLeft, openCredits } from "@/ledger/vendor-credits";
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
import { cx } from "@/ui/cx";
import { BillDetails, BillStatusText } from "./bill-details";
import { CreditDetails, creditStatus } from "./credit-details";
import { NewCredit } from "./new-credit";
import { TypeBill } from "./type-bill";

type Filter = "unpaid" | "paid" | "all" | "credits";
type ItemName = "bill" | "pay" | "credit";

const FILTERS = [
  { value: "unpaid", label: "Unpaid" },
  { value: "paid", label: "Paid" },
  { value: "all", label: "All" },
  { value: "credits", label: "Credits" },
] as const satisfies readonly { value: Filter; label: string }[];

const isUnpaid = (bill: Bill): boolean => amountDue(bill) > 0;

/** What is unpaid is always at hand, and shown by when it is due. The rest goes back for ever, newest first. */
const HISTORY = {
  unpaid: null,
  paid: { list: "bills", show: "paid" },
  all: { list: "bills", show: "all" },
  credits: { list: "vendorCredits" },
} as const satisfies Record<Filter, History | null>;

/** Not the name of any credit. */
const NEW = "new";

export function BillsScreen() {
  const [filter, setFilter] = useState<Filter>("unpaid");
  const { mayChange } = useLedger();
  const item = useOpenItem<ItemName>("bill", "pay", "credit");
  return (
    <Page
      title="Bills"
      aside={
        <div className="flex flex-wrap items-center gap-2">
          <Segmented label="Show bills" value={filter} options={FILTERS} onChange={setFilter} />
          <Link href="/payments" className={BUTTON_LINK}>Payments</Link>
          {filter !== "credits" && <TypeBill />}
          {mayChange && (filter === "credits" ? <Button onClick={() => item.open(NEW, "credit")}>Add a credit</Button> : <Button onClick={() => item.open("bills", "pay")}>Pay bills</Button>)}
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
  readonly item: ReturnType<typeof useOpenItem<ItemName>>;
  readonly mayPay: boolean;
}

function Bills({ books, filter, item: { name, id, open, close }, mayPay }: BillsProps) {
  const openId = name === "bill" ? id : null;
  const creditId = name === "credit" && id !== NEW ? id : null;
  const past = useHistory(HISTORY[filter]);
  const bills = useMemo(() => {
    const history = HISTORY[filter];
    if (history?.list === "vendorCredits") return [];
    if (!history) return books.bills.filter(isUnpaid).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
    return past.hasArrived ? rowsOf(books, history, past.end) : [];
  }, [books, filter, past.hasArrived, past.end]);
  const credits = useMemo(() => {
    if (filter === "unpaid") return openCredits(books).toSorted((a, b) => a.on.localeCompare(b.on));
    return filter === "credits" && past.hasArrived ? rowsOf(books, HISTORY.credits, past.end) : [];
  }, [books, filter, past.hasArrived, past.end]);
  const state = useOpened(creditId ? "vendorCredits" : "bills", creditId ?? openId);
  const credit = creditId ? findById(books.vendorCredits, creditId) : undefined;
  const bill = openId ? findById(books.bills, openId) : undefined;
  const ids = useMemo(() => [...bills, ...credits].map(({ id }) => id), [bills, credits]);
  const openRow = useCallback((next: string) => open(next, credits.some(({ id }) => id === next) ? "credit" : "bill"), [open, credits]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId || creditId ? openRow : undefined);
  useActions(actions);
  const onCredit = sumBy(credits, creditLeft);

  return (
    <>
      {filter === "unpaid" && ids.length > 0 && (
        <div className="mb-8 px-3">
          <Money amount={subtract(sumBy(bills, amountDue), onCredit)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">Owed to vendors{onCredit > 0 && <>, less <Money amount={onCredit} /> they owe you</>}</p>
        </div>
      )}
      {!past.hasArrived || filter === "credits" ? null : bills.length === 0 ? (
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
      {filter === "credits" && past.hasArrived && credits.length === 0 && (
        <EmptyState title="No credits yet">When goods go back or a bill was too high, the vendor sends a credit. Upload it in the queue, or add it here.</EmptyState>
      )}
      {credits.length > 0 && (
        <section className={cx(filter === "unpaid" && "mt-9")}>
          {filter === "unpaid" && <h2 className="mb-1.5 px-3 font-medium">Open credits</h2>}
          <ul>
            {credits.map((one) => (
              <li key={one.id} className="border-b last:border-b-0">
                <DocumentRow
                  ref={register(one.id)}
                  title={vendorName(books, one.vendorId)}
                  detail={`Credit ${one.number}, ${one.reason}`}
                  amount={creditLeft(one) > 0 ? creditLeft(one) : one.amount}
                  status={<span className="text-muted">{creditStatus(one)}</span>}
                  voided={one.voided}
                  isOpen={creditId === one.id}
                  onOpen={() => open(one.id, "credit")}
                  onFocus={() => remember(one.id)}
                />
              </li>
            ))}
          </ul>
        </section>
      )}
      <More past={past} />
      <Drawer open={openId !== null || creditId !== null || (name !== undefined && mayPay)} onClose={close} onClosed={restore}>
        {name === "pay" && id ? (
          <PayBills key={id} books={books} first={id} />
        ) : name === "credit" && id === NEW ? (
          <NewCredit books={books} onDone={(created) => open(created, "credit")} />
        ) : credit ? (
          <CreditDetails key={`${credit.id}-${credit.revision}`} books={books} credit={credit} />
        ) : bill ? (
          <BillDetails key={`${bill.id}-${bill.revision}`} books={books} bill={bill} />
        ) : (
          <Missing state={state} title={creditId ? "This credit does not exist" : "This bill does not exist"} />
        )}
      </Drawer>
    </>
  );
}
