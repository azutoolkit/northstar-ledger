"use client";

import Link from "next/link";
import { type Books, customerName } from "@/ledger/books";
import { invoiceNumber } from "@/ledger/invoices";
import { ZERO, subtract } from "@/ledger/money";
import { type Movement, type Payout, SERVICE_NAMES, contentsOf, feesIn, isUndecided, movementLabel } from "@/ledger/payouts";
import { Section } from "@/features/shared/facts";
import { longDate, plural } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { DrawerLayout } from "@/ui/sheet";

interface PayoutProps {
  readonly books: Books;
  readonly payout: Payout;
}

/** A payout that has not reached the bank. There is nothing to do with it here but to look. */
export function PayoutDetails({ books, payout }: PayoutProps) {
  const waiting = contentsOf(books, payout).movements.filter(isUndecided).length;
  return (
    <DrawerLayout title={`${SERVICE_NAMES[payout.service]} payout`} subtitle={`${payout.amount < 0 ? "Taken back" : "Sent"} on ${longDate(payout.on)}`}>
      <div className="mt-2 mb-6">
        <Money amount={payout.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">
          {waiting > 0 ? `${plural(waiting, "amount", "amounts")} in it ${waiting === 1 ? "needs" : "need"} an explanation before it can be matched.` : "Match it when the bank shows it."}
        </p>
      </div>
      <PayoutContents books={books} payout={payout} />
    </DrawerLayout>
  );
}

/** Everything that adds up to a payout, and what does not come with it. */
export function PayoutContents({ books, payout }: PayoutProps) {
  const contents = contentsOf(books, payout);
  const { payments, movements, previous } = contents;
  const service = SERVICE_NAMES[payout.service];
  const rows = [
    ...payments.map(({ invoice, payment }) => ({
      id: payment.id, label: `${customerName(books, invoice.customerId)}, invoice ${invoiceNumber(invoice)}`, amount: payment.amount, href: `/invoices?invoice=${invoice.id}`,
    })),
    ...movements.filter(({ amount }) => amount !== 0).map((movement) => ({ id: movement.id, label: movementLabel(books, movement), amount: movement.amount, href: placeOf(movement) })),
  ];
  const others = [
    { label: "Fees", amount: subtract(ZERO, feesIn(contents)) },
    { label: `Left at ${service} before`, amount: previous?.left ?? ZERO },
    { label: `Stays at ${service}`, amount: subtract(ZERO, payout.left) },
  ].filter(({ label, amount }) => label === "Fees" || amount !== 0);
  return (
    <Section title="What is in it">
      <ul className="space-y-2.5">
        {rows.map(({ id, label, amount, href }) => (
          <li key={id} className="flex items-baseline justify-between gap-4">
            <Link href={href} className={`min-w-0 ${linkStyle}`}>{label}</Link>
            <Money amount={amount} />
          </li>
        ))}
      </ul>
      <dl className="mt-4 space-y-2.5 border-t pt-4">
        {others.map(({ label, amount }) => (
          <div key={label} className="flex items-baseline justify-between gap-4">
            <dt className="text-muted">{label}</dt>
            <dd><Money amount={amount} /></dd>
          </div>
        ))}
      </dl>
    </Section>
  );
}

/** Once it has reached the bank, only its entry is left to look at. */
const placeOf = ({ id, posted, bankLineId }: Movement): string => (posted && bankLineId ? `/ledger?entry=${posted.entryId}` : `/bank?movement=${id}`);
