"use client";

import { useCallback, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useHistory, useLedger, useOpened } from "@/data/use-ledger";
import { type Books, type Vendor, amountDue, findById } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { creditLeft } from "@/ledger/vendor-credits";
import { useActions } from "@/features/command/actions";
import { BillDetails, BillStatusText } from "@/features/bills/bill-details";
import { CreditDetails, creditStatus } from "@/features/bills/credit-details";
import { VendorBank } from "@/features/bills/vendor-bank";
import { DocumentRow } from "@/features/shared/document-row";
import { mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { Missing } from "@/features/shared/missing";
import { More } from "@/features/shared/more";
import { owedToVendors, owingOf } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { Standing } from "@/features/shared/standing";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Segmented } from "@/ui/field";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";

type Shown = "bills" | "credits";

const SHOWN = [
  { value: "bills", label: "Bills" },
  { value: "credits", label: "Credits" },
] as const satisfies readonly { value: Shown; label: string }[];

const LIST = { href: "/vendors", label: "Vendors" } as const;

export function VendorScreen({ id }: { readonly id: string }) {
  const { books } = useLedger();
  const vendor = books && findById(books.vendors, id);
  return (
    <Page title={vendor?.name ?? "Vendor"} from={LIST}>
      {(loaded) => (vendor ? <Details books={loaded} vendor={vendor} /> : <EmptyState title="This vendor does not exist">The link may come from another company.</EmptyState>)}
    </Page>
  );
}

interface DetailsProps {
  readonly books: Books;
  readonly vendor: Vendor;
}

function Details({ books, vendor }: DetailsProps) {
  return (
    <div className="space-y-12">
      <Standing owing={owingOf(owedToVendors(books, today()), vendor.id)}>You owe them</Standing>
      <VendorBank books={books} vendor={vendor} frame={BankGroup} />
      <Documents books={books} vendor={vendor} />
    </div>
  );
}

const BankGroup: typeof Group = ({ title, aside, children }) => (
  <Group title={title} aside={aside}>
    <div className="max-w-lg px-3">{children}</div>
  </Group>
);

/** Every bill or credit there ever was, the newest first. */
function Documents({ books, vendor }: DetailsProps) {
  const [shown, setShown] = useState<Shown>("bills");
  const { name, id: openId, open, close } = useOpenItem<"bill" | "credit">("bill", "credit");
  const history = useMemo(
    (): Extract<History, { list: "bills" | "vendorCredits" }> => (shown === "bills" ? { list: "bills", show: "all", vendorId: vendor.id } : { list: "vendorCredits", vendorId: vendor.id }),
    [shown, vendor.id],
  );
  const past = useHistory(history);
  const bills = useMemo(() => (history.list === "bills" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const credits = useMemo(() => (history.list === "vendorCredits" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const ids = useMemo(() => [...bills, ...credits].map(({ id }) => id), [bills, credits]);
  const openRow = useCallback((id: string) => open(id, shown === "bills" ? "bill" : "credit"), [open, shown]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? openRow : undefined);
  useActions(actions);
  const state = useOpened(name === "credit" ? "vendorCredits" : "bills", openId);
  const bill = name === "bill" && openId ? findById(books.bills, openId) : undefined;
  const credit = name === "credit" && openId ? findById(books.vendorCredits, openId) : undefined;

  return (
    <Group title={shown === "bills" ? "Bills" : "Credits"} aside={<Segmented label="Show" value={shown} options={SHOWN} onChange={setShown} />}>
      {past.hasArrived && ids.length === 0 && <p className="px-3 text-muted">{shown === "bills" ? "No bills yet." : "No credits yet."}</p>}
      <ul>
        {bills.map((one) => (
          <li key={one.id} className="border-b last:border-b-0">
            <DocumentRow
              ref={register(one.id)}
              title={`Bill ${one.number}`}
              detail={mediumDate(one.billDate)}
              amount={amountDue(one) > 0 ? amountDue(one) : one.amount}
              status={<BillStatusText bill={one} />}
              voided={one.voided}
              isOpen={openId === one.id}
              onOpen={() => openRow(one.id)}
              onFocus={() => remember(one.id)}
            />
          </li>
        ))}
        {credits.map((one) => (
          <li key={one.id} className="border-b last:border-b-0">
            <DocumentRow
              ref={register(one.id)}
              title={`Credit ${one.number}`}
              detail={one.reason}
              amount={creditLeft(one) > 0 ? creditLeft(one) : one.amount}
              status={<span className="text-muted">{creditStatus(one)}</span>}
              voided={one.voided}
              isOpen={openId === one.id}
              onOpen={() => openRow(one.id)}
              onFocus={() => remember(one.id)}
            />
          </li>
        ))}
      </ul>
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {bill ? (
          <BillDetails key={`${bill.id}-${bill.revision}`} books={books} bill={bill} />
        ) : credit ? (
          <CreditDetails key={`${credit.id}-${credit.revision}`} books={books} credit={credit} />
        ) : (
          <Missing state={state} title={name === "credit" ? "This credit does not exist" : "This bill does not exist"} />
        )}
      </Drawer>
    </Group>
  );
}
