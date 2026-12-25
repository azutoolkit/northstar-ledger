"use client";

import Link from "next/link";
import { accountName } from "@/ledger/accounts";
import { type Books, vendorName } from "@/ledger/books";
import { sumBy } from "@/ledger/money";
import { partsOf } from "@/ledger/splitting";
import { type VendorCredit, creditLeft } from "@/ledger/vendor-credits";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { longDate, shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { DrawerLayout } from "@/ui/sheet";
import { BillsOfCredit } from "./use-credit";

export function creditStatus(credit: VendorCredit): string {
  const left = creditLeft(credit);
  if (credit.voided) return "Void";
  if (left === 0) return credit.uses.length > 0 ? "Used" : "Paid out";
  return left < credit.amount ? "Partly used" : `Since ${shortDate(credit.on)}`;
}

export function CreditDetails({ books, credit }: { readonly books: Books; readonly credit: VendorCredit }) {
  const left = creditLeft(credit);
  const entries = books.journal.filter(({ id, source }) => source.id === credit.id || credit.refunds.some(({ entryId }) => entryId === id));
  return (
    <DrawerLayout title={vendorName(books, credit.vendorId)} subtitle={`Credit ${credit.number}`}>
      <div className="mt-2 mb-6">
        <Money amount={left > 0 ? left : credit.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">{left > 0 ? "They owe you this. Use it on a bill, or match it when they send the money." : creditStatus(credit)}</p>
      </div>
      <Facts
        items={[
          ["Vendor", <Link key="vendor" href={`/vendors/${encodeURIComponent(credit.vendorId)}`} className={linkStyle}>{vendorName(books, credit.vendorId)}</Link>],
          ["Dated", longDate(credit.on)],
          ["Reason", credit.reason],
          [credit.split ? "Accounts" : "Account", partsOf(credit).map(({ account }) => accountName(books.accounts, account)).join(", ")],
          ["Amount", <Money key="amount" amount={credit.amount} />],
          ["Used", <Money key="used" amount={sumBy(credit.uses, ({ amount }) => amount)} />],
          ...(credit.refunds.length > 0 ? ([["Paid out", <Money key="refunded" amount={sumBy(credit.refunds, ({ amount }) => amount)} />]] as const) : []),
          ...(credit.proposalId && !credit.voided ? ([["Decision", <Link key="proposal" href={`/?proposal=${credit.proposalId}`} className={linkStyle}>See how it was approved</Link>]] as const) : []),
        ]}
      />
      <BillsOfCredit books={books} credit={credit} />
      <EntryHistory
        books={books}
        entries={entries}
        action={(entry) => {
          const refund = credit.refunds.find(({ entryId }) => entryId === entry.id);
          return refund ? <Link href={`/bank?line=${refund.lineId}`} className={linkStyle}>In the bank</Link> : null;
        }}
      />
    </DrawerLayout>
  );
}
