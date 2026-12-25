"use client";

import { Check, CircleAlert, Plus } from "lucide-react";
import { type ReactNode, useRef, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type SalesDocumentRead, type SalesPayment, useIsSaving, useSalesDocument } from "@/data/use-sales-documents";
import { useWork } from "@/data/use-work";
import { Facts, Section } from "@/features/shared/facts";
import { mediumDate, plural } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { type Books, customerName, findById } from "@/ledger/books";
import { invoiceLabel, itemTotal } from "@/ledger/invoices";
import { formatMoney, sumBy } from "@/ledger/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { NewCustomer } from "./new-customer";

const KINDS = { contract: "Contract", quote: "Quote", order: "Order", invoice: "Invoice" } as const satisfies Record<SalesDocumentRead["facts"]["kind"], string>;
/** More would bury the next payment. The draft has them all. */
const ITEMS_SHOWN = 4;

const amountOf = ({ items }: SalesPayment) => sumBy(items, itemTotal);

function datesOf({ issueDate, dueDate }: SalesPayment): string {
  if (!issueDate) return dueDate ? `No invoice date in the file, due ${mediumDate(dueDate)}` : "No date in the file";
  return dueDate ? `Dated ${mediumDate(issueDate)}, due ${mediumDate(dueDate)}` : `Dated ${mediumDate(issueDate)}`;
}

interface ContractDetailsProps {
  readonly books: Books;
  readonly id: string;
  readonly onOpenInvoice: (id: string) => void;
  readonly onDone: () => void;
}

/** What a contract, a quote, an order or an invoice says, for somebody to check and to bill. */
export function ContractDetails({ id, ...rest }: ContractDetailsProps) {
  const { read, state } = useSalesDocument(id);
  if (!read) return <Missing state={state} title="This file cannot be shown">It was not read yet, or the link comes from another company.</Missing>;
  return <Contract read={read} {...rest} />;
}

function Contract({ books, read, onOpenInvoice, onDone }: Omit<ContractDetailsProps, "id"> & { readonly read: SalesDocumentRead }) {
  const { document, facts, concerns } = read;
  const { mayChange } = useLedger();
  const work = useWork();
  const isSaving = useIsSaving();
  const { show } = useToasts();
  const invoiceOf = new Map(document.billed.map(({ payment, invoiceId }) => [payment, invoiceId]));
  const isOpen = document.status === "READY" && invoiceOf.size < facts.payments.length;
  const canBill = isOpen && mayChange && work !== null;

  const [picked, setPicked] = useState<readonly number[]>(facts.payments.length === 1 ? [0] : []);
  const chosen = picked.filter((place) => !invoiceOf.has(place));
  const [customerPicked, setCustomerPicked] = useState<string | undefined>(undefined);
  // Somebody whose customer could not be saved is asked again.
  const customer = findById(books.customers, customerPicked ?? read.customerId ?? "");
  const [isAdding, setIsAdding] = useState(read.customerId === undefined && facts.buyer.name !== "");
  const [askedToAdd, setAskedToAdd] = useState(false);
  const [tried, setTried] = useState(false);
  const [isBusy, setIsBusy] = useState(false);
  const select = useRef<HTMLSelectElement>(null);

  const refuse = (text: string) => show({ text, tone: "problem" });
  const toggle = (place: number) => setPicked((places) => (places.includes(place) ? places.filter((one) => one !== place) : [...places, place]));

  const bill = async () => {
    if (!work) return;
    setTried(true);
    if (chosen.length === 0) return refuse("Choose at least one payment first.");
    if (!customer) {
      select.current?.focus();
      return refuse(isAdding ? "Add the customer first, or choose one." : "Choose a customer first.");
    }
    setIsBusy(true);
    const made = await work.ask((client, by) => client.billSalesDocument({ ...by, documentId: document.id, customerId: customer.id, payments: chosen }));
    setIsBusy(false);
    if (!made.ok) return refuse(made.error.message);
    setPicked([]);
    setTried(false);
    show({ text: `${plural(chosen.length, "draft", "drafts")} for ${customer.name} made` });
  };

  const putAway = async () => {
    setIsBusy(true);
    const done = await work?.ask((client, by) => client.decideOnSalesDocument({ ...by, documentId: document.id, what: "dismiss" }));
    setIsBusy(false);
    if (done && !done.ok) return refuse(done.error.message);
    onDone();
    show({ text: `${document.name} put away. Upload it again to come back to it.` });
  };

  const total = sumBy(chosen.flatMap((place) => facts.payments[place] ?? []), amountOf);
  const footer = (
    <div className="flex flex-wrap gap-2">
      <Button variant="primary" className="flex-1" disabled={isBusy || isSaving} onClick={() => void bill()}>
        {chosen.length === 0 ? "Make drafts" : `Make ${plural(chosen.length, "draft", "drafts")}, ${formatMoney(total)}`}
      </Button>
      <Button disabled={isBusy} onClick={() => void putAway()}>Done with this file</Button>
    </div>
  );

  return (
    <DrawerLayout title={facts.buyer.name || document.name} subtitle={facts.number ? `${KINDS[facts.kind]} ${facts.number}` : KINDS[facts.kind]} footer={canBill ? footer : undefined}>
      {facts.summary && <p className="mt-1 mb-6 text-pretty">{facts.summary}</p>}
      <Facts
        items={[
          ["Original", <Original key="original" id={document.id} name={document.name} />],
          ["All payments", <Money key="all" amount={sumBy(facts.payments, amountOf)} />],
        ]}
      />
      {document.status === "DONE" && <p className="mt-6 text-pretty text-muted">This file was put away. Upload it again to bill the rest of it.</p>}
      {concerns.length > 0 && (
        <Section title="Look at this first">
          <ul className="space-y-2.5">
            {concerns.map((concern) => (
              <li key={concern} className="flex items-start gap-3">
                <CircleAlert aria-hidden className="mt-0.5 size-4 shrink-0 text-muted" />
                <span className="min-w-0 flex-1 text-pretty">{concern}</span>
              </li>
            ))}
          </ul>
        </Section>
      )}
      {canBill && (
        <Section title="Bill to">
          <Field label="Customer" error={tried && !customer ? "Choose a customer" : undefined}>
            {(control) => (
              <select {...control} ref={select} value={customer?.id ?? ""} onChange={(event) => setCustomerPicked(event.target.value)}>
                <option value="" disabled>Choose a customer</option>
                {books.customers.map(({ id, name }) => (
                  <option key={id} value={id}>{name}</option>
                ))}
              </select>
            )}
          </Field>
          {isAdding ? (
            <>
              {!customer && facts.buyer.name && <p className="mt-3 text-pretty text-muted">{facts.buyer.name} is not a customer yet. This is what the file says about them.</p>}
              <NewCustomer
                from={facts.buyer}
                takesFocus={askedToAdd}
                onAdded={(added) => {
                  setCustomerPicked(added.id);
                  setIsAdding(false);
                  select.current?.focus();
                }}
                onCancel={() => {
                  setIsAdding(false);
                  select.current?.focus();
                }}
              />
            </>
          ) : (
            <Button variant="ghost" className="mt-1 -ml-3" onClick={() => { setAskedToAdd(true); setIsAdding(true); }}>
              <Plus aria-hidden className="size-4" />
              New customer
            </Button>
          )}
        </Section>
      )}
      <Section title={facts.payments.length === 1 ? "Payment" : "Payments"}>
        <ul className="border-y">
          {facts.payments.map((payment, place) => {
            const invoiceId = invoiceOf.get(place);
            return (
              <li key={place} className="border-b py-3 last:border-b-0">
                {invoiceId !== undefined ? (
                  <PaymentRow
                    payment={payment}
                    mark={<Check aria-hidden className="mt-0.5 size-4 shrink-0 text-accent" />}
                    status={<button type="button" className={linkStyle} onClick={() => onOpenInvoice(invoiceId)}>{billedAs(books, invoiceId)}</button>}
                  />
                ) : canBill ? (
                  <label className="block cursor-pointer">
                    <PaymentRow
                      payment={payment}
                      mark={<input type="checkbox" className="mt-0.5 size-4 shrink-0 accent-accent" checked={picked.includes(place)} onChange={() => toggle(place)} />}
                    />
                  </label>
                ) : (
                  <PaymentRow payment={payment} />
                )}
              </li>
            );
          })}
        </ul>
      </Section>
    </DrawerLayout>
  );
}

function billedAs(books: Books, invoiceId: string): string {
  const invoice = findById(books.invoices, invoiceId);
  // One that was paid long ago is not among the open work.
  return invoice ? `${invoiceLabel(invoice)} for ${customerName(books, invoice.customerId)}` : "On an invoice";
}

interface PaymentRowProps {
  readonly payment: SalesPayment;
  readonly mark?: ReactNode;
  readonly status?: ReactNode;
}

/** Only what a label may hold, because the whole row can be pressed. */
function PaymentRow({ payment, mark, status }: PaymentRowProps) {
  const { label, items, note } = payment;
  const [only] = items;
  // One item with the payment's own name says nothing new.
  const shown = items.length === 1 && only?.description === label && only.quantity === 1 ? [] : items.slice(0, ITEMS_SHOWN);
  return (
    <span className="flex items-start gap-3">
      {mark}
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline justify-between gap-4">
          <span className="min-w-0 font-medium text-pretty wrap-anywhere">{label}</span>
          <Money amount={amountOf(payment)} className="font-medium" />
        </span>
        <span className="mt-0.5 block text-muted">{datesOf(payment)}</span>
        {shown.map((item, index) => (
          <span key={index} className="mt-1 flex items-baseline justify-between gap-4 text-muted">
            <span className="min-w-0 wrap-anywhere">{item.description}</span>
            {item.quantity > 1 && <span className="figures shrink-0">{item.quantity} × {formatMoney(item.unitPrice)}</span>}
          </span>
        ))}
        {items.length > ITEMS_SHOWN && shown.length > 0 && <span className="mt-1 block text-muted">and {plural(items.length - ITEMS_SHOWN, "more item", "more items")}</span>}
        {note && <span className="mt-1 block text-pretty text-muted">{note}</span>}
        {status && <span className="mt-1 block">{status}</span>}
      </span>
    </span>
  );
}

/** The file itself opens in a tab of its own, where it can run nothing. */
function Original({ id, name }: { readonly id: string; readonly name: string }) {
  return (
    <a href={`/v1/sales-documents/${encodeURIComponent(id)}/file`} target="_blank" rel="noreferrer" className={`${linkStyle} block truncate`}>
      {name}
      <span className="sr-only">, opens the original in a new tab</span>
    </a>
  );
}
