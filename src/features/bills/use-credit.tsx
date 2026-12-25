"use client";

import Link from "next/link";
import { type ReactNode, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type Bill, type Books, amountDue } from "@/ledger/books";
import { type Cents, cents, formatMoney, parseMoney } from "@/ledger/money";
import { reservedIn } from "@/ledger/payment-runs";
import { type VendorCredit, creditLeft, openCredits, usesOn } from "@/ledger/vendor-credits";
import { Section } from "@/features/shared/facts";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { AmountField, submitting } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { useCreditCommands } from "./use-credit-commands";

/** As much of the credit as the bill can take. */
export const mostOf = (credit: VendorCredit, bill: Bill): Cents => cents(Math.min(creditLeft(credit), amountDue(bill)));

interface UsableProps {
  readonly credit: VendorCredit;
  readonly bill: Bill;
  readonly children: ReactNode;
}

/** One credit and one bill it can go on. All of it is suggested, and less can be typed. */
function Usable({ credit, bill, children }: UsableProps) {
  const { send } = useCreditCommands();
  const [isOpen, setOpen] = useState(false);
  const most = mostOf(credit, bill);
  const [text, setText] = useState(() => formatMoney(most));
  const amount = parseMoney(text);
  const error = !amount ? "Enter an amount like 1,250.00" : amount > most ? `At most ${formatMoney(most)}` : undefined;
  return (
    <li>
      <div className="flex items-center justify-between gap-4">
        <span className="min-w-0">{children}</span>
        {!isOpen && <Button aria-label={`Use credit ${credit.number} on bill ${bill.number}`} onClick={() => setOpen(true)} className="shrink-0">Use credit</Button>}
      </div>
      {isOpen && (
        <form noValidate className="mt-3" onSubmit={submitting(() => amount && !error && send({ type: "use_vendor_credit", creditId: credit.id, revision: credit.revision, billId: bill.id, amount }))}>
          <AmountField amountText={text} amountError={error} onAmount={setText} />
          <div className="mt-3 flex justify-end gap-2">
            <Button variant="ghost" onClick={() => setOpen(false)}>Cancel</Button>
            <Button type="submit" variant="primary" disabled={Boolean(error)}>Use {amount && !error ? formatMoney(amount) : "credit"}</Button>
          </div>
        </form>
      )}
    </li>
  );
}

function Used({ credit, useId, amount, children }: { readonly credit: VendorCredit; readonly useId: string; readonly amount: Cents; readonly children: ReactNode }) {
  const { mayChange } = useLedger();
  const { send } = useCreditCommands();
  return (
    <li className="flex items-center justify-between gap-4">
      <span className="min-w-0">
        {children}
        <span className="block text-muted"><Money amount={amount} /> used</span>
      </span>
      {mayChange && (
        <Button variant="ghost" className="-mr-3 shrink-0" onClick={() => send({ type: "take_back_credit_use", creditId: credit.id, revision: credit.revision, useId })}>
          Take back
        </Button>
      )}
    </li>
  );
}

/** The credits on a bill, and those of the vendor that could go on it. */
export function CreditsOnBill({ books, bill }: { readonly books: Books; readonly bill: Bill }) {
  const { mayChange } = useLedger();
  const used = usesOn(books, bill.id);
  const open = mayChange && amountDue(bill) > 0 && !reservedIn(books, bill.id) ? openCredits(books, bill.vendorId) : [];
  if (used.length + open.length === 0) return null;
  const link = (credit: VendorCredit) => <Link href={`/bills?credit=${credit.id}`} replace className={linkStyle}>Credit {credit.number}</Link>;
  return (
    <Section title="Credits">
      <ul className="space-y-3">
        {used.map(({ credit, use }) => (
          <Used key={use.id} credit={credit} useId={use.id} amount={use.amount}>{link(credit)}</Used>
        ))}
        {open.map((credit) => (
          <Usable key={credit.id} credit={credit} bill={bill}>
            {link(credit)}
            <span className="block text-muted"><Money amount={creditLeft(credit)} /> left</span>
          </Usable>
        ))}
      </ul>
    </Section>
  );
}

/** The bills a credit is on, and those it could go on. */
export function BillsOfCredit({ books, credit }: { readonly books: Books; readonly credit: VendorCredit }) {
  const { mayChange } = useLedger();
  const open = mayChange && creditLeft(credit) > 0
    ? books.bills.filter((bill) => bill.vendorId === credit.vendorId && amountDue(bill) > 0 && !reservedIn(books, bill.id)).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate))
    : [];
  if (credit.uses.length + open.length === 0) return null;
  const link = (id: string, number: string) => <Link href={`/bills?bill=${id}`} replace className={linkStyle}>Bill {number}</Link>;
  return (
    <Section title="Bills">
      <ul className="space-y-3">
        {credit.uses.map((use) => (
          <Used key={use.id} credit={credit} useId={use.id} amount={use.amount}>{link(use.billId, books.bills.find(({ id }) => id === use.billId)?.number ?? "")}</Used>
        ))}
        {open.map((bill) => (
          <Usable key={bill.id} credit={credit} bill={bill}>
            {link(bill.id, bill.number)}
            <span className="block text-muted"><Money amount={amountDue(bill)} /> owed</span>
          </Usable>
        ))}
      </ul>
    </Section>
  );
}
