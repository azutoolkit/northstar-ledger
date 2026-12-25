"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { accountName } from "@/ledger/accounts";
import { type Bill, type BillStatus, type Books, amountDue, billStatus, findById, vendorName } from "@/ledger/books";
import { isIsoDate } from "@/ledger/calendar";
import { entriesOf } from "@/ledger/journal";
import { formatMoney } from "@/ledger/money";
import { billPaymentLines } from "@/ledger/paying";
import { reservedIn } from "@/ledger/payment-runs";
import { partsOf } from "@/ledger/splitting";
import { payableAccount } from "@/ledger/vendor-accounts";
import { type Action, useActions } from "@/features/command/actions";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { dueLabel, longDate, partlyPaidLabel } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { PRIMARY_LINK, linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { PaymentForm, readAmount } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { DrawerLayout } from "@/ui/sheet";
import { CreditsOnBill } from "./use-credit";
import { useBillCommands } from "./use-bill-commands";
import { VendorBank } from "./vendor-bank";

export function BillStatusText({ bill }: { readonly bill: Bill }) {
  const status: BillStatus = billStatus(bill, today());
  return (
    <span className={status === "Overdue" ? "text-stop" : "text-muted"}>
      {status === "Paid" || status === "Void" ? status : status === "Partly paid" ? partlyPaidLabel(bill.dueDate) : dueLabel(bill.dueDate)}
    </span>
  );
}

export function BillDetails({ books, bill }: { readonly books: Books; readonly bill: Bill }) {
  const { mayChange } = useLedger();
  const { send } = useBillCommands();
  const due = amountDue(bill);
  const vendor = findById(books.vendors, bill.vendorId);
  const [isPaying, setPaying] = useState(false);
  const [amountText, setAmountText] = useState(() => formatMoney(due));
  const [date, setDate] = useState<string>(today());
  const amount = readAmount(amountText, due);
  const reserved = reservedIn(books, bill.id);
  const canPay = mayChange && due > 0 && !reserved;
  const isPayable = books.ways.length > 0 && bill.billDate <= today() && payableAccount(books, bill.vendorId) !== undefined;
  const on = { billId: bill.id, revision: bill.revision };

  const actions = useMemo<readonly Action[]>(
    () => (canPay ? [{ id: "record-payment", label: "Record a payment", shortcut: "P", group: "Here", run: () => setPaying(true) }] : []),
    [canPay],
  );
  useActions(actions);

  const footer = isPaying ? (
    <PaymentForm
      periods={books.periods} of="bill" dateLabel="Paid on" notBefore={bill.billDate} amountText={amountText} amountError={amount.error} date={date}
      onAmount={setAmountText} onDate={setDate} onCancel={() => setPaying(false)}
      onSubmit={() => amount.value && isIsoDate(date) && send({ type: "record_bill_payment", ...on, amount: amount.value, on: date })}
    />
  ) : (
    <div className="flex flex-wrap items-center justify-end gap-x-4 gap-y-3">
      <p className="flex-1 basis-40 text-pretty text-muted">{isPayable ? "Pay it from here, or record what you paid elsewhere." : "Pay it at your bank, then record it here."}</p>
      <div className="flex gap-2">
        <Button variant={isPayable ? "secondary" : "primary"} shortcut="P" onClick={() => setPaying(true)}>Record payment</Button>
        {isPayable && <Link href={`/bills?pay=${bill.id}`} replace className={PRIMARY_LINK}>Pay</Link>}
      </div>
    </div>
  );

  return (
    <DrawerLayout title={vendorName(books, bill.vendorId)} subtitle={`Bill ${bill.number}`} footer={canPay && footer}>
      <div className="mt-2 mb-6">
        <Money amount={due > 0 ? due : bill.amount} className="text-figure font-medium" />
        <p className="mt-1"><BillStatusText bill={bill} /></p>
        {reserved && <p className="mt-1"><Link href={`/payments?payment=${reserved.id}`} className={linkStyle}>In payment {reserved.number}</Link>, which was not sent yet</p>}
      </div>
      {canPay && isPaying && amount.value && (
        <div className="mb-7">
          <JournalPreview caption="Journal entry this will post" lines={billPaymentLines(amount.value)} />
        </div>
      )}
      <Facts
        items={[
          ["Vendor", <Link key="vendor" href={`/vendors/${encodeURIComponent(bill.vendorId)}`} className={linkStyle}>{vendorName(books, bill.vendorId)}</Link>],
          ["Bill date", longDate(bill.billDate)],
          ["Due date", longDate(bill.dueDate)],
          [bill.split ? "Accounts" : "Account", bill.opening ? "In the opening balances" : partsOf(bill).map(({ account }) => accountName(books.accounts, account)).join(", ")],
          ["Amount", <Money key="amount" amount={bill.amount} />],
          ["Paid", <Money key="paid" amount={bill.paid} />],
          ...(bill.credited ? ([["Credits", <Money key="credited" amount={bill.credited} />]] as const) : []),
          ...(bill.proposalId && !bill.voided
            ? ([["Decision", <Link key="proposal" href={`/?proposal=${bill.proposalId}`} className={linkStyle}>See how it was approved</Link>]] as const)
            : []),
        ]}
      />
      <CreditsOnBill books={books} bill={bill} />
      {vendor && due > 0 && <VendorBank books={books} vendor={vendor} />}
      <EntryHistory
        books={books}
        entries={entriesOf(books.journal, bill)}
        action={(entry) => {
          const payment = books.billPayments.find((candidate) => candidate.entryId === entry.id);
          if (payment?.returnedLineId) return <Link href={`/bank?line=${payment.returnedLineId}`} className={linkStyle}>Came back</Link>;
          if (payment?.returnedOn) return <span className="text-muted">Came back</span>;
          if (payment?.bankLineId) return <Link href={`/bank?line=${payment.bankLineId}`} className={linkStyle}>In the bank</Link>;
          return payment && mayChange && payment.via !== "PLAID" ? (
            <Button variant="ghost" className="-mt-2 -mr-3" onClick={() => send({ type: "reverse_bill_payment", ...on, paymentId: payment.id })}>
              Take back
            </Button>
          ) : null;
        }}
      />
    </DrawerLayout>
  );
}
