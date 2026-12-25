"use client";

import { Plus, X } from "lucide-react";
import { type FormEvent, useRef, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { useSalesDocuments } from "@/data/use-sales-documents";
import { isAccountCode, revenueAccounts } from "@/ledger/accounts";
import { type Books, customerName, personName } from "@/ledger/books";
import { type Invoice, invoiceTotal, issueLines, salesTax, subtotal } from "@/ledger/invoices";
import { MAX_ITEMS } from "@/ledger/invoicing";
import { formatMoney } from "@/ledger/money";
import { AccountOptions } from "@/features/shared/account-options";
import { Section } from "@/features/shared/facts";
import { longDate, shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { JournalPreview } from "@/features/shared/journal-preview";
import { Money } from "@/features/shared/money";
import { Button, IconButton } from "@/ui/button";
import { Field, Switch } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { percent } from "./describe";
import { NewCustomer } from "./new-customer";
import { useInvoiceCommands } from "./use-invoice-commands";
import { type InvoiceDraft, typedItemTotal, useInvoiceDraft } from "./use-invoice-draft";

interface InvoiceEditorProps {
  readonly books: Books;
  readonly invoice: Invoice | undefined;
  /** Who a new one is for, where that is known. */
  readonly customerId?: string | undefined;
  readonly onDone: () => void;
  readonly onOpenFile: (documentId: string) => void;
}

export function InvoiceEditor({ books, invoice, customerId, onDone, onOpenFile }: InvoiceEditorProps) {
  const { mayChange } = useLedger();
  const draft = useInvoiceDraft(books, invoice, customerId);
  const { send, refuse } = useInvoiceCommands();
  // Errors wait for the first attempt: nobody wants red on a form they have just opened.
  const [tried, setTried] = useState(false);
  const [discarding, setDiscarding] = useState(false);
  const form = useRef<HTMLFormElement>(null);
  // The sheet stays up while it slides away; a second press must not send twice.
  const isDone = useRef(false);
  const { typed, terms, notBefore, changed } = draft;
  const file = useSalesDocuments().documents.find(({ billed }) => billed.some(({ invoiceId }) => invoiceId === invoice?.id));
  const on = { invoiceId: typed.invoiceId, revision: invoice?.revision ?? 0 };

  const finish = (went: boolean) => {
    if (!went) return;
    isDone.current = true;
    onDone();
  };

  const submit = (type: "save_invoice" | "finalize_invoice") => {
    if (isDone.current) return;
    if (terms && notBefore && type === "finalize_invoice") return refuse(`This invoice is dated ${longDate(notBefore)}, and can be finalized from that day on.`);
    if (terms) return finish(send({ type, ...on, terms }));
    setTried(true);
    refuse("Fix the highlighted fields first.");
    requestAnimationFrame(() => form.current?.querySelector<HTMLElement>("[aria-invalid=true]")?.focus());
  };

  const onSubmit = (event: FormEvent) => {
    event.preventDefault();
    submit("save_invoice");
  };

  const footer = discarding ? (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-40 flex-1 text-pretty text-muted">Nothing was posted, so the draft simply goes away.</p>
      <div className="flex gap-2">
        <Button variant="ghost" onClick={() => setDiscarding(false)}>Keep it</Button>
        <Button variant="danger" autoFocus onClick={() => !isDone.current && finish(send({ type: "void_invoice", ...on }))}>
          Discard draft
        </Button>
      </div>
    </div>
  ) : (
    <div className="flex flex-wrap gap-2">
      <Button variant="primary" className="flex-1" onClick={() => submit("finalize_invoice")}>Finalize</Button>
      <Button type="submit" form="invoice-form" disabled={invoice !== undefined && !changed}>Save draft</Button>
      {invoice && <Button variant="danger" onClick={() => setDiscarding(true)}>Discard</Button>}
    </div>
  );

  return (
    <DrawerLayout
      title={invoice ? customerName(books, invoice.customerId) : "New invoice"}
      subtitle={invoice ? `Draft by ${personName(books, invoice.preparedBy)}` : "It gets its number when you finalize it"}
      footer={mayChange ? footer : undefined}
    >
      {invoice?.note && <p className="mt-1 mb-6 text-pretty">{invoice.note}</p>}
      {file && (
        <p className="-mt-3 mb-6">
          <button type="button" className={linkStyle} onClick={() => onOpenFile(file.id)}>See the file and all it asks for</button>
        </p>
      )}
      {changed && (
        <p className="mb-5 flex items-center justify-between gap-4 text-muted">
          Not saved yet
          <Button variant="ghost" className="-my-2 -mr-3" onClick={() => { draft.discard(); setTried(false); }}>
            {invoice ? "Undo changes" : "Clear"}
          </Button>
        </p>
      )}
      <form id="invoice-form" ref={form} noValidate onSubmit={onSubmit}>
        <Terms books={books} draft={draft} showErrors={tried} />
        <Items books={books} draft={draft} showErrors={tried} />
        {books.policy.salesTaxBps > 0 && (
          <Switch
            label={`Charge ${percent(books.policy.salesTaxBps)} sales tax`}
            className="-mx-2.5 mt-4"
            checked={typed.taxed}
            onChange={(event) => draft.set({ taxed: event.target.checked })}
          />
        )}
      </form>
      {terms ? (
        <>
          <dl className="mt-4 grid grid-cols-[1fr_auto] gap-y-2 border-t pt-4">
            {terms.taxBps > 0 && (
              <>
                <dt className="text-muted">Subtotal</dt>
                <dd className="text-right"><Money amount={subtotal(terms)} /></dd>
                <dt className="text-muted">Sales tax</dt>
                <dd className="text-right"><Money amount={salesTax(terms)} /></dd>
              </>
            )}
            <dt className="font-medium">Total</dt>
            <dd className="text-right font-medium"><Money amount={invoiceTotal(terms)} /></dd>
          </dl>
          <Section title="What finalizing will post" aside={<span className="text-muted">{shortDate(terms.issueDate)}</span>}>
            <JournalPreview caption="Journal entry finalizing will post" lines={issueLines(terms)} />
          </Section>
        </>
      ) : (
        <p className="mt-4 border-t pt-4 text-muted">The total and the entry appear once every field is filled in.</p>
      )}
    </DrawerLayout>
  );
}

interface PartProps {
  readonly draft: InvoiceDraft;
  readonly showErrors: boolean;
}

function Terms({ books, draft, showErrors }: PartProps & { readonly books: Books }) {
  const { typed, errors, notBefore, set, setCustomer } = draft;
  const [isAdding, setIsAdding] = useState(books.customers.length === 0);
  return (
    <div className="grid grid-cols-2 gap-x-3 gap-y-4 pt-1">
      <div className="col-span-2">
        <Field label="Customer" error={showErrors ? errors.customerId : undefined}>
          {(control) => (
            <select {...control} value={typed.customerId} onChange={(event) => setCustomer(event.target.value)}>
              <option value="" disabled>Choose a customer</option>
              {books.customers.map((customer) => (
                <option key={customer.id} value={customer.id}>{customer.name}</option>
              ))}
            </select>
          )}
        </Field>
        {isAdding ? (
          <NewCustomer
            onAdded={(customer) => {
              setCustomer(customer.id, customer.termsDays);
              setIsAdding(false);
            }}
            onCancel={() => setIsAdding(false)}
          />
        ) : (
          <Button variant="ghost" className="mt-1 -ml-3" onClick={() => setIsAdding(true)}>
            <Plus aria-hidden className="size-4" />
            New customer
          </Button>
        )}
      </div>
      {/* A date that is there but wrong is worth saying at once. */}
      <Field label="Invoice date" error={errors.issueDate}>
        {(control) => <input {...control} type="date" value={typed.issueDate} onChange={(event) => set({ issueDate: event.target.value })} />}
      </Field>
      <Field label="Due date" error={errors.dueDate}>
        {(control) => <input {...control} type="date" value={typed.dueDate} onChange={(event) => set({ dueDate: event.target.value })} />}
      </Field>
      {notBefore && <p className="col-span-2 text-pretty text-muted">It can be finalized from {longDate(notBefore)} on. Until then it stays a draft.</p>}
    </div>
  );
}

function Items({ books, draft, showErrors }: PartProps & { readonly books: Books }) {
  const accounts = revenueAccounts(books.accounts);
  const { typed, errors, setItem, addItem, removeItem } = draft;
  return (
    <Section title="Items">
      <ol className="space-y-5">
        {typed.items.map((item, index) => {
          const wrong = showErrors ? errors.items[index] : undefined;
          return (
            <li key={item.key}>
              <fieldset>
                <legend className="sr-only">Item {index + 1}</legend>
                <div className="flex items-start gap-1">
                  <div className="min-w-0 flex-1">
                    <Field label="Description" error={wrong?.description}>
                      {(control) => (
                        <input {...control} autoComplete="off" maxLength={120} value={item.description} onChange={(event) => setItem(item.key, { description: event.target.value })} />
                      )}
                    </Field>
                  </div>
                  {typed.items.length > 1 && (
                    <IconButton label={`Remove item ${index + 1}`} className="mt-6.5 -mr-2" onClick={() => removeItem(item.key)}>
                      <X className="size-4" />
                    </IconButton>
                  )}
                </div>
                <div className="mt-3 grid grid-cols-[5.5rem_1fr_1fr] gap-x-3">
                  <Field label="Quantity" error={wrong?.quantity}>
                    {({ className, ...control }) => (
                      <input {...control} inputMode="numeric" autoComplete="off" value={item.quantity} onChange={(event) => setItem(item.key, { quantity: event.target.value })} className={`${className} figures text-right`} />
                    )}
                  </Field>
                  <Field label="Price each" error={wrong?.unitPrice}>
                    {({ className, ...control }) => (
                      <input {...control} inputMode="decimal" autoComplete="off" placeholder="0.00" value={item.unitPrice} onChange={(event) => setItem(item.key, { unitPrice: event.target.value })} className={`${className} figures text-right`} />
                    )}
                  </Field>
                  <div className="min-w-0 text-right">
                    <p className="mb-1.5 text-muted">Amount</p>
                    <p className="figures truncate leading-9">{formatMoney(typedItemTotal(item))}</p>
                  </div>
                </div>
                {/* Most companies sell one kind of thing, and are not asked. */}
                {(accounts.length > 1 || wrong?.account) && (
                  <div className="mt-3">
                    <Field label="Account" error={wrong?.account}>
                      {(control) => (
                        <select {...control} value={item.account} onChange={(event) => { const chosen = event.target.value; if (isAccountCode(chosen)) setItem(item.key, { account: chosen }); }}>
                          <AccountOptions accounts={accounts} all={books.accounts} chosen={item.account} />
                        </select>
                      )}
                    </Field>
                  </div>
                )}
              </fieldset>
            </li>
          );
        })}
      </ol>
      {typed.items.length < MAX_ITEMS && (
        <Button variant="ghost" className="mt-3 -ml-3" onClick={addItem}>
          <Plus aria-hidden className="size-4" />
          Add item
        </Button>
      )}
    </Section>
  );
}
