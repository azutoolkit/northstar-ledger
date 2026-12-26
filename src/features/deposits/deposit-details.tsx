"use client";

import Link from "next/link";
import { type Books, customerName, findById } from "@/ledger/books";
import { type Deposit, depositLeft } from "@/ledger/deposits";
import { sumBy } from "@/ledger/money";
import { SERVICE_NAMES } from "@/ledger/payouts";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { longDate, shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { DrawerLayout } from "@/ui/sheet";
import { RequestLink } from "./deposit-link";
import { InvoicesOfDeposit } from "./use-deposit";

export function depositStatus(deposit: Deposit): string {
  const left = depositLeft(deposit);
  if (deposit.voided) return "Taken back";
  if (left === 0) return deposit.uses.length > 0 ? "Used" : "Paid back";
  return left < deposit.amount ? "Partly used" : `Since ${shortDate(deposit.on)}`;
}

/** Where money came in or went out: a line of the bank, or a payment service. */
function Place({ books, lineId, movementId }: { readonly books: Books; readonly lineId?: string | undefined; readonly movementId?: string | undefined }) {
  if (lineId !== undefined) return <Link href={`/bank?line=${lineId}`} className={linkStyle}>In the bank</Link>;
  if (movementId === undefined) return null;
  const movement = findById(books.movements, movementId);
  return <Link href={`/bank?movement=${movementId}`} className={linkStyle}>{movement ? `At ${SERVICE_NAMES[movement.service]}` : "At the service"}</Link>;
}

export function DepositDetails({ books, deposit }: { readonly books: Books; readonly deposit: Deposit }) {
  const left = depositLeft(deposit);
  const request = books.depositRequests.find(({ depositId }) => depositId === deposit.id);
  const made = new Set([deposit.entryId, ...deposit.uses.map(({ entryId }) => entryId), ...deposit.refunds.map(({ entryId }) => entryId)]);
  return (
    <DrawerLayout title={customerName(books, deposit.customerId)} subtitle={`Deposit of ${longDate(deposit.on)}`}>
      <div className="mt-2 mb-6">
        <Money amount={left > 0 ? left : deposit.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">{left > 0 ? "You owe them this until it pays an invoice or goes back." : depositStatus(deposit)}</p>
      </div>
      <Facts
        items={[
          ["Came in", <Place key="origin" books={books} lineId={deposit.lineId} movementId={deposit.movementId} />],
          ...(request ? ([["Asked for", <RequestLink key="request" request={request} />]] as const) : []),
          ["Amount", <Money key="amount" amount={deposit.amount} />],
          ["Used", <Money key="used" amount={sumBy(deposit.uses, ({ amount }) => amount)} />],
          ...(deposit.refunds.length > 0 ? ([["Paid back", <Money key="refunded" amount={sumBy(deposit.refunds, ({ amount }) => amount)} />]] as const) : []),
        ]}
      />
      <InvoicesOfDeposit books={books} deposit={deposit} />
      <EntryHistory
        books={books}
        entries={books.journal.filter(({ id }) => made.has(id))}
        action={(entry) => {
          const refund = deposit.refunds.find(({ entryId }) => entryId === entry.id);
          return refund ? <Place books={books} lineId={refund.lineId} movementId={refund.movementId} /> : null;
        }}
      />
    </DrawerLayout>
  );
}
