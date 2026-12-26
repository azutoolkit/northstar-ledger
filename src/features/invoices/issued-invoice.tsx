"use client";

import Link from "next/link";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName, findById, personName } from "@/ledger/books";
import { isIsoDate } from "@/ledger/calendar";
import {
  type Invoice, amountCredited, amountPaid, creditLines, invoiceDue, invoiceLabel, invoiceStatus, invoiceTotal, itemTotal, paymentLines, salesTax, subtotal, writeOffLines,
} from "@/ledger/invoices";
import { voidable } from "@/ledger/invoicing";
import { type JournalLine, entriesOf, reversedLines } from "@/ledger/journal";
import { checkOwnersLimit } from "@/ledger/limits";
import { type Cents, ZERO, add, formatMoney, sumBy } from "@/ledger/money";
import { SERVICE_NAMES } from "@/ledger/payouts";
import { type Action, useActions } from "@/features/command/actions";
import { DepositsOnInvoice } from "@/features/deposits/use-deposit";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts, Section } from "@/features/shared/facts";
import { longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { AmountField, type AmountFormProps, PaymentForm, readAmount, submitting } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { percent } from "./describe";
import { InvoiceDelivery } from "./invoice-delivery";
import { InvoiceStatusText } from "./invoice-status";
import { SendInvoice } from "./send-invoice";
import { useInvoiceCommands } from "./use-invoice-commands";

type Mode = "read" | "payment" | "credit" | "void" | "write_off" | "send";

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
  const { actor } = useSession();
  const isOwed = due > 0;
  /** Why this person may not let go of that much, if they may not. */
  const tooMuch = (sum: Cents): string | undefined => {
    const allowed = checkOwnersLimit(books, actor.id, sum);
    return allowed.ok ? undefined : allowed.error.message;
  };
  const canSettle = mayChange && isOwed;
  const canSend = mayChange && invoice.state !== "VOID";

  const actions = useMemo<readonly Action[]>(
    () => [
      ...(canSettle
        ? ([
            { id: "record-payment", label: "Record a payment", shortcut: "P", group: "Here", run: () => setMode("payment") },
            { id: "credit-invoice", label: "Credit this invoice", shortcut: "C", group: "Here", run: () => setMode("credit") },
          ] as const)
        : []),
      ...(canSend ? ([{ id: "send-invoice", label: "Send this invoice", shortcut: "S", group: "Here", run: () => setMode("send") }] as const) : []),
    ],
    [canSettle, canSend],
  );
  useActions(actions);

  const preview = previewLines(books, invoice, mode, amount.value);
  const back = () => setMode("read");
  const footer = {
    read: canSettle || canSend ? <Choices invoice={invoice} canSettle={canSettle} canSend={canSend} onChoose={setMode} /> : undefined,
    send: undefined,
    payment: (
      <PaymentForm
        periods={books.periods} of="invoice" dateLabel="Received on" notBefore={invoice.issueDate} amountText={amountText} amountError={amount.error} date={date} onAmount={setAmountText} onDate={setDate} onCancel={back}
        onSubmit={() => amount.value && isIsoDate(date) && send({ type: "record_payment", ...on, amount: amount.value, on: date })}
      />
    ),
    credit: (
      <CreditForm
        amountText={amountText} amountError={amount.error ?? tooMuch(add(amountCredited(invoice), amount.value ?? ZERO))} reason={reason} onAmount={setAmountText} onReason={setReason} onCancel={back}
        onSubmit={() => amount.value && send({ type: "credit_invoice", ...on, amount: amount.value, reason })}
      />
    ),
    void: <Confirm text="This posts the opposite entry today. The number stays used." problem={tooMuch(invoiceTotal(invoice))} label="Void invoice" onCancel={back} onConfirm={() => send({ type: "void_invoice", ...on })} />,
    write_off: <Confirm text="You stop expecting this money. This cannot be undone here." problem={tooMuch(due)} label="Write off" onCancel={back} onConfirm={() => send({ type: "write_off_invoice", ...on })} />,
  }[mode];

  if (mode === "send") return <SendInvoice books={books} invoice={invoice} onDone={back} />;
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
          ["Customer", <Link key="customer" href={`/customers/${encodeURIComponent(invoice.customerId)}`} className={linkStyle}>{customerName(books, invoice.customerId)}</Link>],
          ["Invoice date", longDate(invoice.issueDate)],
          ["Due date", longDate(invoice.dueDate)],
          ["Prepared by", personName(books, invoice.preparedBy)],
          ...(amountPaid(invoice) > 0 ? ([["Paid", <Money key="paid" amount={amountPaid(invoice)} />]] as const) : []),
          ...(invoice.deposited ? ([["From deposits", <Money key="deposited" amount={invoice.deposited} />]] as const) : []),
          ...onlinePayments(invoice),
          ...(amountCredited(invoice) > 0 ? ([["Credited", <Money key="credited" amount={amountCredited(invoice)} />]] as const) : []),
          ...(invoice.credits.length > 0 ? ([["Credited for", invoice.credits.map((note) => note.reason).join("; ")]] as const) : []),
        ]}
      />
      <Items invoice={invoice} />
      <DepositsOnInvoice books={books} invoice={invoice} />
      <InvoiceDelivery books={books} invoice={invoice} />
      <EntryHistory
        books={books}
        entries={entriesOf(books.journal, invoice)}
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

/** Which services took money for it, and what they kept. */
function onlinePayments(invoice: Invoice): readonly (readonly [string, string])[] {
  const services = new Set(invoice.payments.flatMap(({ service }) => service ?? []));
  return [...services].map((service) => {
    const fees = invoice.payments.filter((payment) => payment.service === service).map(({ fee }) => fee);
    const known = fees.filter((fee) => fee !== undefined);
    return [`Through ${SERVICE_NAMES[service]}`, known.length < fees.length ? "Fee not known yet" : `${formatMoney(sumBy(known, (fee) => fee))} in fees`];
  });
}

function previewLines(books: Books, invoice: Invoice, mode: Mode, amount: Cents | null): readonly JournalLine[] | null {
  switch (mode) {
    case "read":
    case "send":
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

interface ChoicesProps {
  readonly invoice: Invoice;
  readonly canSettle: boolean;
  readonly canSend: boolean;
  readonly onChoose: (mode: Mode) => void;
}

function Choices({ invoice, canSettle, canSend, onChoose }: ChoicesProps) {
  return (
    <div className="flex flex-wrap gap-2">
      {canSettle && <Button variant="primary" shortcut="P" className="flex-1" onClick={() => onChoose("payment")}>Record payment</Button>}
      {canSend && <Button shortcut="S" onClick={() => onChoose("send")}>Send</Button>}
      {canSettle && <Button shortcut="C" onClick={() => onChoose("credit")}>Credit</Button>}
      {canSettle && invoiceStatus(invoice, today()) === "Overdue" && <Button variant="danger" onClick={() => onChoose("write_off")}>Write off</Button>}
      {canSettle && voidable(invoice).ok && <Button variant="danger" onClick={() => onChoose("void")}>Void</Button>}
    </div>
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
  /** Why it cannot be done, if it cannot. */
  readonly problem?: string | undefined;
  readonly label: string;
  readonly onCancel: () => void;
  readonly onConfirm: () => void;
}

function Confirm({ text, problem, label, onCancel, onConfirm }: ConfirmProps) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-40 flex-1 text-pretty text-muted">{problem ?? text}</p>
      <div className="flex gap-2">
        <Button variant="ghost" autoFocus={problem !== undefined} onClick={onCancel}>Keep it</Button>
        <Button variant="danger" autoFocus={problem === undefined} disabled={problem !== undefined} onClick={onConfirm}>{label}</Button>
      </div>
    </div>
  );
}
