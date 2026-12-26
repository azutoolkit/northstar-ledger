"use client";

import Link from "next/link";
import { type ReactNode, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { type Deposit, depositLeft, depositsOn, openDeposits } from "@/ledger/deposits";
import { type Invoice, invoiceDue, invoiceLabel } from "@/ledger/invoices";
import { type Cents, cents, formatMoney, parseMoney } from "@/ledger/money";
import { Section } from "@/features/shared/facts";
import { shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { AmountField, submitting } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { DepositLink } from "./deposit-link";
import { useDepositCommands } from "./use-deposit-commands";

/** As much of the deposit as the invoice can take. */
const mostOf = (deposit: Deposit, invoice: Invoice): Cents => cents(Math.min(depositLeft(deposit), invoiceDue(invoice)));

const nameOf = (deposit: Deposit): string => `Deposit of ${shortDate(deposit.on)}`;

interface UsableProps {
  readonly deposit: Deposit;
  readonly invoice: Invoice;
  readonly children: ReactNode;
}

/** One deposit and one invoice it can pay. All of it is suggested, and less can be typed. */
function Usable({ deposit, invoice, children }: UsableProps) {
  const { send } = useDepositCommands();
  const [isOpen, setOpen] = useState(false);
  const most = mostOf(deposit, invoice);
  const [text, setText] = useState(() => formatMoney(most));
  const amount = parseMoney(text);
  const error = !amount ? "Enter an amount like 1,250.00" : amount > most ? `At most ${formatMoney(most)}` : undefined;
  return (
    <li>
      <div className="flex items-center justify-between gap-4">
        <span className="min-w-0">{children}</span>
        {!isOpen && <Button aria-label={`Use ${nameOf(deposit).toLowerCase()} on ${invoiceLabel(invoice).toLowerCase()}`} onClick={() => setOpen(true)} className="shrink-0">Use deposit</Button>}
      </div>
      {isOpen && (
        <form noValidate className="mt-3" onSubmit={submitting(() => amount && !error && send({ type: "use_deposit", depositId: deposit.id, revision: deposit.revision, invoiceId: invoice.id, amount }))}>
          <AmountField amountText={text} amountError={error} onAmount={setText} />
          <div className="mt-3 flex justify-end gap-2">
            <Button variant="ghost" onClick={() => setOpen(false)}>Cancel</Button>
            <Button type="submit" variant="primary" disabled={Boolean(error)}>Use {amount && !error ? formatMoney(amount) : "deposit"}</Button>
          </div>
        </form>
      )}
    </li>
  );
}

interface UsedProps {
  readonly deposit: Deposit;
  readonly useId: string;
  readonly amount: Cents;
  /** Missing while the server has not sent it. */
  readonly invoice: Invoice | undefined;
  readonly children: ReactNode;
}

function Used({ deposit, useId, amount, invoice, children }: UsedProps) {
  const { mayChange } = useLedger();
  const { send } = useDepositCommands();
  return (
    <li className="flex items-center justify-between gap-4">
      <span className="min-w-0">
        {children}
        <span className="block text-muted"><Money amount={amount} /> used</span>
      </span>
      {mayChange && invoice?.state === "ISSUED" && (
        <Button variant="ghost" className="-mr-3 shrink-0" onClick={() => send({ type: "take_back_deposit_use", depositId: deposit.id, revision: deposit.revision, useId })}>
          Take back
        </Button>
      )}
    </li>
  );
}

/** The deposits an invoice was paid with, and those of the customer that could pay it. */
export function DepositsOnInvoice({ books, invoice }: { readonly books: Books; readonly invoice: Invoice }) {
  const { mayChange } = useLedger();
  const used = depositsOn(books, invoice.id);
  const open = mayChange && invoiceDue(invoice) > 0 ? openDeposits(books, invoice.customerId) : [];
  if (used.length + open.length === 0) return null;
  return (
    <Section title="Deposits">
      <ul className="space-y-3">
        {used.map(({ deposit, use }) => (
          <Used key={use.id} deposit={deposit} useId={use.id} amount={use.amount} invoice={invoice}><DepositLink deposit={deposit}>{nameOf(deposit)}</DepositLink></Used>
        ))}
        {open.map((deposit) => (
          <Usable key={deposit.id} deposit={deposit} invoice={invoice}>
            <DepositLink deposit={deposit}>{nameOf(deposit)}</DepositLink>
            <span className="block text-muted"><Money amount={depositLeft(deposit)} /> left</span>
          </Usable>
        ))}
      </ul>
    </Section>
  );
}

/** The invoices a deposit has paid, and those it could pay. */
export function InvoicesOfDeposit({ books, deposit }: { readonly books: Books; readonly deposit: Deposit }) {
  const { mayChange } = useLedger();
  const open = mayChange && depositLeft(deposit) > 0
    ? books.invoices.filter((invoice) => invoice.customerId === deposit.customerId && invoiceDue(invoice) > 0).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate))
    : [];
  if (deposit.uses.length + open.length === 0) return null;
  const link = (id: string, label: string) => <Link href={`/invoices?invoice=${encodeURIComponent(id)}`} className={linkStyle}>{label}</Link>;
  return (
    <Section title="Invoices">
      <ul className="space-y-3">
        {deposit.uses.map((use) => {
          const invoice = findById(books.invoices, use.invoiceId);
          return <Used key={use.id} deposit={deposit} useId={use.id} amount={use.amount} invoice={invoice}>{link(use.invoiceId, invoice ? invoiceLabel(invoice) : "Invoice")}</Used>;
        })}
        {open.map((invoice) => (
          <Usable key={invoice.id} deposit={deposit} invoice={invoice}>
            {link(invoice.id, invoiceLabel(invoice))}
            <span className="block text-muted"><Money amount={invoiceDue(invoice)} /> owed</span>
          </Usable>
        ))}
      </ul>
    </Section>
  );
}
