"use client";

import { useState } from "react";
import { today } from "@/data/clock";
import { type Books, findById } from "@/ledger/books";
import { addDays, isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import type { Invoice, InvoiceTerms } from "@/ledger/invoices";
import { checkTerms } from "@/ledger/invoicing";
import { type ItemErrors, type TypedItem, blankItem, contentOfItems, readItems, typedItems } from "./typed-items";

/** The address of an invoice that does not exist yet. */
export const NEW_INVOICE = "new";

/** What is typed, which may not make sense yet. */
interface Typed {
  readonly invoiceId: string;
  readonly customerId: string;
  readonly issueDate: string;
  readonly dueDate: string;
  readonly taxed: boolean;
  readonly items: readonly TypedItem[];
}

interface DraftErrors {
  readonly customerId?: string;
  readonly issueDate?: string;
  readonly dueDate?: string;
  readonly items: readonly ItemErrors[];
}

/**
 * What was typed but not saved, for as long as the page is open. Closing the drawer, moving to another invoice or a
 * failed save loses nothing. The key names the revision it was typed against: when the invoice changes elsewhere, the
 * old text is left behind instead of overwriting that change.
 */
const unsaved = new Map<string, Typed>();

const USUAL_TERMS = 30;

const termsOf = (books: Books, customerId: string): number => findById(books.customers, customerId)?.termsDays ?? USUAL_TERMS;

const blank = (books: Books, customerId = ""): Typed => ({
  invoiceId: crypto.randomUUID(), customerId, issueDate: today(), dueDate: addDays(today(), termsOf(books, customerId)), taxed: true, items: [blankItem()],
});

const typedFrom = (invoice: Invoice): Typed => ({
  invoiceId: invoice.id,
  customerId: invoice.customerId,
  issueDate: invoice.issueDate,
  dueDate: invoice.dueDate,
  taxed: invoice.taxBps > 0,
  items: typedItems(invoice.items),
});

function issueDateError(books: Books, date: string): string | undefined {
  if (!isIsoDate(date)) return "Enter a date";
  // A day that is still to come is fine for a draft. Its month may not exist yet.
  return date > today() || isPeriodOpen(books.periods, date) ? undefined : "This date is in a closed period";
}

function dueDateError(date: string, issueDate: string): string | undefined {
  if (!isIsoDate(date)) return "Enter a date";
  return date < issueDate ? "This is before the invoice date" : undefined;
}

function read(books: Books, typed: Typed): { terms: InvoiceTerms | null; errors: DraftErrors } {
  const { customerId, issueDate, dueDate } = typed;
  const { items, errors: itemErrors } = readItems(books, typed.items);
  const issueError = issueDateError(books, issueDate);
  const dueError = dueDateError(dueDate, issueDate);
  const errors: DraftErrors = {
    ...(customerId ? {} : { customerId: "Choose a customer" }),
    ...(issueError ? { issueDate: issueError } : {}),
    ...(dueError ? { dueDate: dueError } : {}),
    items: itemErrors,
  };
  if (issueError || dueError || !isIsoDate(issueDate) || !isIsoDate(dueDate) || !items) return { terms: null, errors };
  const checked = checkTerms(books, { customerId, issueDate, dueDate, items, taxBps: typed.taxed ? books.policy.salesTaxBps : 0 });
  return { terms: checked.ok ? checked.value : null, errors };
}

const contentOf = ({ customerId, issueDate, dueDate, taxed, items }: Typed): string =>
  JSON.stringify([customerId, issueDate, dueDate, taxed, contentOfItems(items)]);

/** A new invoice may be started for one customer. What is typed for them is kept apart from one for anybody. */
export function useInvoiceDraft(books: Books, invoice: Invoice | undefined, startWith?: string) {
  const slot = invoice ? `${invoice.id}-${invoice.revision}` : `${NEW_INVOICE}-${startWith ?? ""}`;
  const [original, setOriginal] = useState<Typed>(() => (invoice ? typedFrom(invoice) : blank(books, startWith)));
  const [typed, setTyped] = useState<Typed>(() => {
    const kept = unsaved.get(slot);
    // The new invoice that was being typed exists by now: this is the next one.
    const isDone = !invoice && kept !== undefined && findById(books.invoices, kept.invoiceId) !== undefined;
    return kept && !isDone ? kept : original;
  });

  const change = (next: Typed) => {
    unsaved.set(slot, next);
    setTyped(next);
  };

  const { terms, errors } = read(books, typed);
  return {
    typed,
    terms,
    errors,
    /** The day it is dated, while that is still to come. Nothing is posted before it. */
    notBefore: isIsoDate(typed.issueDate) && typed.issueDate > today() ? typed.issueDate : undefined,
    changed: contentOf(typed) !== contentOf(original),
    set: (fields: Partial<Pick<Typed, "issueDate" | "dueDate" | "taxed">>) => change({ ...typed, ...fields }),
    /** Each customer has terms of their own, so the due date follows. */
    /** Somebody added a moment ago is not in the books yet, so their terms are given. */
    setCustomer: (customerId: string, termsDays = termsOf(books, customerId)) =>
      change({ ...typed, customerId, ...(isIsoDate(typed.issueDate) ? { dueDate: addDays(typed.issueDate, termsDays) } : {}) }),
    setItems: (items: readonly TypedItem[]) => change({ ...typed, items }),
    discard: () => {
      unsaved.delete(slot);
      const fresh = invoice ? original : blank(books, startWith);
      setOriginal(fresh);
      setTyped(fresh);
    },
  };
}

export type InvoiceDraft = ReturnType<typeof useInvoiceDraft>;
