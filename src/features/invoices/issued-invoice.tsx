"use client";

import Link from "next/link";
import { type FormEvent, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName, findById, personName } from "@/ledger/books";
import { isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import {
  type Invoice, amountCredited, amountPaid, creditLines, invoiceDue, invoiceLabel, invoiceStatus, invoiceTotal, itemTotal, paymentLines, salesTax, subtotal, writeOffLines,
} from "@/ledger/invoices";
import { voidable } from "@/ledger/invoicing";
import { type JournalLine, entriesOf, reversedLines } from "@/ledger/journal";
import { type Cents, formatMoney, parseMoney } from "@/ledger/money";
import { type Action, useActions } from "@/features/command/actions";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts, Section } from "@/features/shared/facts";
import { longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { percent } from "./describe";
import { InvoiceStatusText } from "./invoice-status";
import { useInvoiceCommands } from "./use-invoice-commands";

type Mode = "read" | "payment" | "credit" | "void" | "write_off";

interface IssuedInvoiceProps {
  readonly books: Books;
  readonly invoice: Invoice;
}

/** A finalized invoice. Nothing on it can be edited: every correction is an entry of its own. */
export function IssuedInvoice({ books, invoice }: IssuedInvoiceProps) {
  const { send } = useInvoiceCommands();
  const [mode, setMode] = useState<Mode>("read");
  const due = invoiceDue(invoice);
  const [amountText, setAmountText] = useState(() => formatMoney(due));
  const [date, setDate] = useState<string>(today());
  const [reason, setReason] = useState("");
  const on = { invoiceId: invoice.id, revision: invoice.revision };
  const amount = readAmount(amountText, due);
  const { mayChange } = useLedger();
  const isOwed = due > 0;
  const canSettle = mayChange && isOwed;

  const actions = useMemo<readonly Action[]>(
    () =>
      canSettle
        ? [
            { id: "record-payment", label: "Record a payment", shortcut: "P", group: "Here", run: () => setMode("payment") },
            { id: "credit-invoice", label: "Credit this invoice", shortcut: "C", group: "Here", run: () => setMode("credit") },
          ]
        : [],
    [canSettle],
  );
  useActions(actions);

  const preview = previewLines(books, invoice, mode, amount.value);
  const back = () => setMode("read");
  const footer = {
    read: canSettle ? <Choices invoice={invoice} onChoose={setMode} /> : undefined,
    payment: (
      <PaymentForm
        books={books} invoice={invoice} amountText={amountText} amountError={amount.error} date={date} onAmount={setAmountText} onDate={setDate} onCancel={back}
        onSubmit={() => amount.value && isIsoDate(date) && send({ type: "record_payment", ...on, amount: amount.value, on: date })}
      />
    ),
    credit: (
      <CreditForm
        amountText={amountText} amountError={amount.error} reason={reason} onAmount={setAmountText} onReason={setReason} onCancel={back}
        onSubmit={() => amount.value && send({ type: "credit_invoice", ...on, amount: amount.value, reason })}
      />
    ),
    void: <Confirm text="This posts the opposite entry today. The number stays used." label="Void invoice" onCancel={back} onConfirm={() => send({ type: "void_invoice", ...on })} />,
    write_off: <Confirm text="You stop expecting this money. This cannot be undone here." label="Write off" onCancel={back} onConfirm={() => send({ type: "write_off_invoice", ...on })} />,
  }[mode];

  return (
    <DrawerLayout title={customerName(books, invoice.customerId)} subtitle={invoiceLabel(invoice)} footer={footer}>
      <div className="mt-2 mb-6">
        <Money amount={isOwed ? due : invoiceTotal(invoice)} className="text-figure font-medium" />
        <p className="mt-1"><InvoiceStatusText invoice={invoice} /></p>
      </div>
      {preview && (
        <div className="mb-7">
          <JournalPreview caption="Journal entry this will post" lines={preview} />
        </div>
      )}
      <Facts
        items={[
          ["Invoice date", longDate(invoice.issueDate)],
          ["Due date", longDate(invoice.dueDate)],
          ["Prepared by", personName(books, invoice.preparedBy)],
          ...(amountPaid(invoice) > 0 ? ([["Paid", <Money key="paid" amount={amountPaid(invoice)} />]] as const) : []),
          ...(amountCredited(invoice) > 0 ? ([["Credited", <Money key="credited" amount={amountCredited(invoice)} />]] as const) : []),
          ...(invoice.credits.length > 0 ? ([["Credited for", invoice.credits.map((note) => note.reason).join("; ")]] as const) : []),
        ]}
      />
      <Items invoice={invoice} />
      <EntryHistory
        books={books}
        entries={entriesOf(books.journal, invoice.id)}
        action={(entry) => {
          const payment = invoice.payments.find((candidate) => candidate.entryId === entry.id);
          if (payment?.bankLineId) return <Link href={`/bank?line=${payment.bankLineId}`} className={linkStyle}>In the bank</Link>;
          return payment && mayChange && invoice.state === "ISSUED" ? (
            <Button variant="ghost" className="-mt-2 -mr-3" onClick={() => send({ type: "reverse_payment", ...on, paymentId: payment.id })}>
              Take back
            </Button>
          ) : null;
        }}
      />
    </DrawerLayout>
  );
}

function readAmount(text: string, due: Cents): { readonly value: Cents | null; readonly error?: string } {
  const value = parseMoney(text);
  if (!value) return { value: null, error: "Enter an amount like 1,250.00" };
  return value > due ? { value: null, error: `Only ${formatMoney(due)} is owed` } : { value };
}

function previewLines(books: Books, invoice: Invoice, mode: Mode, amount: Cents | null): readonly JournalLine[] | null {
  switch (mode) {
    case "read":
      return null;
    case "payment":
      return amount && paymentLines(amount);
    case "credit":
      return amount && creditLines(invoice, amount);
    case "void":
      return reversedLines(findById(books.journal, invoice.entryId ?? "")?.lines ?? []);
    case "write_off":
      return writeOffLines(invoiceDue(invoice));
  }
}

function Items({ invoice }: { readonly invoice: Invoice }) {
  const tax = salesTax(invoice);
  return (
    <Section title="Items">
      <table className="w-full">
        <caption className="sr-only">What was billed</caption>
        <thead className="sr-only">
          <tr><th scope="col">Item</th><th scope="col">Amount</th></tr>
        </thead>
        <tbody>
          {invoice.items.map((item, index) => (
            <tr key={index}>
              <th scope="row" className="pb-3 pr-4 text-left font-normal">
                {item.description}
                <span className="figures block text-muted">{item.quantity.toLocaleString("en-US")} × <Money amount={item.unitPrice} /></span>
              </th>
              <td className="pb-3 text-right align-top"><Money amount={itemTotal(item)} /></td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          {tax > 0 && (
            <>
              <TotalRow label="Subtotal" amount={subtotal(invoice)} />
              <TotalRow label={`Sales tax, ${percent(invoice.taxBps)}`} amount={tax} />
            </>
          )}
          <tr>
            <th scope="row" className="border-t pt-2.5 text-left font-medium">Total</th>
            <td className="border-t pt-2.5 text-right font-medium"><Money amount={invoiceTotal(invoice)} /></td>
          </tr>
        </tfoot>
      </table>
    </Section>
  );
}

function TotalRow({ label, amount }: { readonly label: string; readonly amount: Cents }) {
  return (
    <tr>
      <th scope="row" className="pb-2 text-left font-normal text-muted">{label}</th>
      <td className="pb-2 text-right"><Money amount={amount} /></td>
    </tr>
  );
}

function Choices({ invoice, onChoose }: { readonly invoice: Invoice; readonly onChoose: (mode: Mode) => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <Button variant="primary" shortcut="P" className="flex-1" onClick={() => onChoose("payment")}>Record payment</Button>
      <Button shortcut="C" onClick={() => onChoose("credit")}>Credit</Button>
      {invoiceStatus(invoice, today()) === "Overdue" && <Button variant="danger" onClick={() => onChoose("write_off")}>Write off</Button>}
      {voidable(invoice).ok && <Button variant="danger" onClick={() => onChoose("void")}>Void</Button>}
    </div>
  );
}

interface AmountFormProps {
  readonly amountText: string;
  readonly amountError: string | undefined;
  readonly onAmount: (text: string) => void;
  readonly onCancel: () => void;
  readonly onSubmit: () => void;
}

function AmountField({ amountText, amountError, onAmount }: Pick<AmountFormProps, "amountText" | "amountError" | "onAmount">) {
  return (
    <Field label="Amount" error={amountError}>
      {({ className, ...control }) => (
        <input {...control} autoFocus inputMode="decimal" autoComplete="off" value={amountText} onChange={(event) => onAmount(event.target.value)} className={`${className} figures text-right`} />
      )}
    </Field>
  );
}

const submitting = (submit: () => void) => (event: FormEvent) => {
  event.preventDefault();
  submit();
};

interface PaymentFormProps extends AmountFormProps {
  readonly books: Books;
  readonly invoice: Invoice;
  readonly date: string;
  readonly onDate: (date: string) => void;
}

function paymentDateError(books: Books, invoice: Invoice, date: string): string | undefined {
  if (!isIsoDate(date)) return "Enter a date";
  if (date > today()) return "This date is in the future";
  if (date < invoice.issueDate) return "This is before the invoice";
  return isPeriodOpen(books.periods, date) ? undefined : "This date is in a closed period";
}

function PaymentForm({ books, invoice, date, onDate, onCancel, onSubmit, ...amount }: PaymentFormProps) {
  const dateError = paymentDateError(books, invoice, date);
  return (
    <form noValidate onSubmit={submitting(onSubmit)}>
      <div className="grid grid-cols-2 gap-3">
        <AmountField {...amount} />
        <Field label="Received on" error={dateError}>
          {(control) => <input {...control} type="date" value={date} onChange={(event) => onDate(event.target.value)} />}
        </Field>
      </div>
      <div className="mt-3 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={Boolean(amount.amountError ?? dateError)}>Record payment</Button>
      </div>
    </form>
  );
}

interface CreditFormProps extends AmountFormProps {
  readonly reason: string;
  readonly onReason: (reason: string) => void;
}

function CreditForm({ reason, onReason, onCancel, onSubmit, ...amount }: CreditFormProps) {
  return (
    <form noValidate onSubmit={submitting(onSubmit)}>
      <div className="grid grid-cols-[9rem_1fr] gap-3">
        <AmountField {...amount} />
        <Field label="Why credit it?">
          {(control) => <input {...control} autoComplete="off" maxLength={200} placeholder="Two bags arrived torn" value={reason} onChange={(event) => onReason(event.target.value)} />}
        </Field>
      </div>
      <div className="mt-3 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={Boolean(amount.amountError) || !reason.trim()}>Post credit note</Button>
      </div>
    </form>
  );
}

interface ConfirmProps {
  readonly text: string;
  readonly label: string;
  readonly onCancel: () => void;
  readonly onConfirm: () => void;
}

function Confirm({ text, label, onCancel, onConfirm }: ConfirmProps) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-40 flex-1 text-pretty text-muted">{text}</p>
      <div className="flex gap-2">
        <Button variant="ghost" onClick={onCancel}>Keep it</Button>
        <Button variant="danger" autoFocus onClick={onConfirm}>{label}</Button>
      </div>
    </div>
  );
}
