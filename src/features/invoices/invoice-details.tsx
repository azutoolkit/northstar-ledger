"use client";

import { type Books, findById } from "@/ledger/books";
import { DrawerLayout } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { isDiscarded } from "./describe";
import { InvoiceEditor } from "./invoice-editor";
import { IssuedInvoice } from "./issued-invoice";
import { NEW_INVOICE } from "./use-invoice-draft";

interface InvoiceDetailsProps {
  readonly books: Books;
  readonly id: string;
  readonly onDone: () => void;
}

/** What the drawer shows: a draft is a form, a finalized invoice is a record. */
export function InvoiceDetails({ books, id, onDone }: InvoiceDetailsProps) {
  if (id === NEW_INVOICE) return <InvoiceEditor key={id} books={books} invoice={undefined} onDone={onDone} />;
  const invoice = findById(books.invoices, id);
  if (!invoice || isDiscarded(invoice)) {
    return (
      <DrawerLayout title="Not found">
        <EmptyState title="This invoice does not exist">It was discarded, or the link comes from other sample data.</EmptyState>
      </DrawerLayout>
    );
  }
  // A new version is a new review: a form filled in against the old one is closed.
  const key = `${invoice.id}-${invoice.revision}`;
  return invoice.state === "DRAFT" ? (
    <InvoiceEditor key={key} books={books} invoice={invoice} onDone={onDone} />
  ) : (
    <IssuedInvoice key={key} books={books} invoice={invoice} />
  );
}
