"use client";

import Link from "next/link";
import { useMemo } from "react";
import { type Books, findById } from "@/ledger/books";
import { totalOf } from "@/ledger/payment-runs";
import { useActions } from "@/features/command/actions";
import { DocumentRow } from "@/features/shared/document-row";
import { plural } from "@/features/shared/format";
import { BUTTON_LINK } from "@/features/shared/link-style";
import { Missing } from "@/features/shared/missing";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { PaymentDetails } from "./payment-details";
import { PaymentStatusText } from "./payment-status";
import { PlaidMoneyLine } from "./plaid-money";
import { WAY_NAMES } from "./way-names";

export function PaymentsScreen() {
  return (
    <Page title="Payments" aside={<Link href="/bills" className={BUTTON_LINK}>Bills</Link>}>
      {(books) => <Payments books={books} />}
    </Page>
  );
}

function Payments({ books }: { readonly books: Books }) {
  const { id: openId, open, close } = useOpenItem("payment");
  const runs = useMemo(() => books.paymentRuns.toSorted((a, b) => b.number - a.number), [books.paymentRuns]);
  const ids = useMemo(() => runs.map(({ id }) => id), [runs]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);
  const run = openId ? findById(books.paymentRuns, openId) : undefined;

  return (
    <>
      <PlaidMoneyLine books={books} />
      {runs.length === 0 ? (
        <EmptyState title="No payments yet" action={<Link href="/bills?pay=bills" className={BUTTON_LINK}>Pay bills</Link>}>
          Choose bills to pay together. They are listed here with what became of them.
        </EmptyState>
      ) : (
        <>
          <ul>
            {runs.map((one) => (
              <li key={one.id} className="border-b last:border-b-0">
                <DocumentRow
                  ref={register(one.id)}
                  title={`Payment ${one.number}`}
                  detail={`${plural(one.items.length, "bill", "bills")}, ${WAY_NAMES[one.way].toLowerCase()}`.replace("plaid", "Plaid")}
                  amount={totalOf(one)}
                  status={<PaymentStatusText run={one} />}
                  voided={one.status === "CANCELLED"}
                  isOpen={openId === one.id}
                  onOpen={() => open(one.id)}
                  onFocus={() => remember(one.id)}
                />
              </li>
            ))}
          </ul>
          <p className="mt-6 px-3 text-pretty text-muted">Everything that is open, and what was prepared in the last 90 days. Each bill lists its own payments for ever.</p>
        </>
      )}
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {run ? <PaymentDetails key={run.id} books={books} run={run} /> : <Missing state="ready" title="This payment is not here">It may be older than 90 days. Its bills still list it.</Missing>}
      </Drawer>
    </>
  );
}
