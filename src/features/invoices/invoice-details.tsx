"use client";

import { useOpened } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { isDiscarded } from "@/ledger/invoices";
import { Missing } from "@/features/shared/missing";
import { InvoiceEditor } from "./invoice-editor";
import { IssuedInvoice } from "./issued-invoice";
import { NEW_INVOICE } from "./use-invoice-draft";

interface InvoiceDetailsProps {
  readonly books: Books;
  readonly id: string;
  /** Who a new invoice is for, where that is known. */
  readonly customerId?: string;
  readonly onDone: () => void;
  /** Shows the contract a draft was made from. */
  readonly onOpenFile: (documentId: string) => void;
}

/** What the drawer shows: a draft is a form, a finalized invoice is a record. */
export function InvoiceDetails({ books, id, customerId, onDone, onOpenFile }: InvoiceDetailsProps) {
  const state = useOpened("invoices", id === NEW_INVOICE ? null : id);
  if (id === NEW_INVOICE) return <InvoiceEditor key={id} books={books} invoice={undefined} customerId={customerId} onDone={onDone} onOpenFile={onOpenFile} />;
  const invoice = findById(books.invoices, id);
  if (!invoice || isDiscarded(invoice)) {
    return <Missing state={state} title="This invoice does not exist">It was discarded, or the link comes from other sample data.</Missing>;
  }
  // A new version is a new review: a form filled in against the old one is closed.
  const key = `${invoice.id}-${invoice.revision}`;
  return invoice.state === "DRAFT" ? (
    <InvoiceEditor key={key} books={books} invoice={invoice} onDone={onDone} onOpenFile={onOpenFile} />
  ) : (
    <IssuedInvoice key={key} books={books} invoice={invoice} />
  );
}
