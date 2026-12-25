"use client";

import { useState } from "react";
import { today } from "@/data/clock";
import { type AccountCode, revenueAccounts } from "@/ledger/accounts";
import { type Books, findById } from "@/ledger/books";
import { addDays, isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import type { Invoice, InvoiceItem, InvoiceTerms } from "@/ledger/invoices";
import { MAX_QUANTITY, MAX_UNIT_PRICE, checkTerms } from "@/ledger/invoicing";
import { type Cents, ZERO, cents, formatMoney, parseMoney } from "@/ledger/money";

/** The address of an invoice that does not exist yet. */
export const NEW_INVOICE = "new";

interface TypedItem {
  readonly key: string;
  readonly description: string;
  readonly quantity: string;
  readonly unitPrice: string;
  readonly account: AccountCode;
}

/** What is typed, which may not make sense yet. */
interface Typed {
  readonly invoiceId: string;
  readonly customerId: string;
  readonly issueDate: string;
  readonly dueDate: string;
  readonly taxed: boolean;
  readonly items: readonly TypedItem[];
}

type ItemErrors = Partial<Record<"description" | "quantity" | "unitPrice" | "account", string>>;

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

/** What an item is for when it does not say. */
const USUAL: AccountCode = "4010";

const blankItem = (): TypedItem => ({ key: crypto.randomUUID(), description: "", quantity: "1", unitPrice: "", account: USUAL });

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
  items: invoice.items.map((item, index) => ({
    key: String(index), description: item.description, quantity: String(item.quantity), unitPrice: formatMoney(item.unitPrice), account: item.account ?? USUAL,
  })),
});

const readQuantity = (text: string): number | null => {
  const value = /^\d{1,4}$/.test(text.trim()) ? Number(text) : 0;
  return value >= 1 && value <= MAX_QUANTITY ? value : null;
};

const readPrice = (text: string): Cents | null => {
  const value = parseMoney(text);
  return value && value <= MAX_UNIT_PRICE ? value : null;
};

/** What the item comes to so far, or nothing while it cannot be told. */
export const typedItemTotal = (item: TypedItem): Cents => cents((readQuantity(item.quantity) ?? 0) * (readPrice(item.unitPrice) ?? ZERO));

function readItem(books: Books, item: TypedItem): { errors: ItemErrors; item: InvoiceItem | null } {
  const description = item.description.trim();
  const quantity = readQuantity(item.quantity);
  const unitPrice = readPrice(item.unitPrice);
  const isInUse = revenueAccounts(books.accounts).some(({ code }) => code === item.account);
  return {
    errors: {
      ...(description ? {} : { description: "Say what this is" }),
      ...(quantity ? {} : { quantity: "A whole number" }),
      ...(unitPrice ? {} : { unitPrice: "Like 1,250.00" }),
      ...(isInUse ? {} : { account: "Choose an account that is in use" }),
    },
    item: description && quantity && unitPrice && isInUse ? { description, quantity, unitPrice, ...(item.account === USUAL ? {} : { account: item.account }) } : null,
  };
}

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
  const rows = typed.items.map((item) => readItem(books, item));
  const issueError = issueDateError(books, issueDate);
  const dueError = dueDateError(dueDate, issueDate);
  const errors: DraftErrors = {
    ...(customerId ? {} : { customerId: "Choose a customer" }),
    ...(issueError ? { issueDate: issueError } : {}),
    ...(dueError ? { dueDate: dueError } : {}),
    items: rows.map((row) => row.errors),
  };
  const items = rows.flatMap((row) => (row.item ? [row.item] : []));
  if (issueError || dueError || !isIsoDate(issueDate) || !isIsoDate(dueDate) || items.length !== rows.length) return { terms: null, errors };
  const checked = checkTerms(books, { customerId, issueDate, dueDate, items, taxBps: typed.taxed ? books.policy.salesTaxBps : 0 });
  return { terms: checked.ok ? checked.value : null, errors };
}

const contentOf = ({ customerId, issueDate, dueDate, taxed, items }: Typed): string =>
  JSON.stringify([customerId, issueDate, dueDate, taxed, items.map(({ description, quantity, unitPrice, account }) => [description, quantity, unitPrice, account])]);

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
    setItem: (key: string, fields: Partial<Omit<TypedItem, "key">>) =>
      change({ ...typed, items: typed.items.map((item) => (item.key === key ? { ...item, ...fields } : item)) }),
    addItem: () => change({ ...typed, items: [...typed.items, blankItem()] }),
    removeItem: (key: string) => change({ ...typed, items: typed.items.filter((item) => item.key !== key) }),
    discard: () => {
      unsaved.delete(slot);
      const fresh = invoice ? original : blank(books, startWith);
      setOriginal(fresh);
      setTyped(fresh);
    },
  };
}

export type InvoiceDraft = ReturnType<typeof useInvoiceDraft>;
