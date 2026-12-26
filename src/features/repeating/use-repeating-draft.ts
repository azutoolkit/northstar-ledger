"use client";

import { useState } from "react";
import { today } from "@/data/clock";
import { type Books, findById } from "@/ledger/books";
import { isIsoDate } from "@/ledger/calendar";
import { type RepeatingInvoice, type RepeatingTerms, type Rhythm, nextDay } from "@/ledger/repeating";
import { type ItemErrors, type TypedItem, blankItem, readItems, typedItems } from "@/features/invoices/typed-items";

interface Typed {
  readonly customerId: string;
  readonly items: readonly TypedItem[];
  readonly taxed: boolean;
  readonly every: Rhythm;
  readonly firstDay: string;
  /** Empty for none. */
  readonly lastDay: string;
  readonly sends: boolean;
}

interface Errors {
  readonly customerId?: string;
  readonly firstDay?: string;
  readonly lastDay?: string;
  readonly items: readonly ItemErrors[];
}

const typedFrom = ({ customerId, items, taxBps, every, firstDay, lastDay, sends }: RepeatingInvoice): Typed => ({
  customerId, items: typedItems(items), taxed: taxBps > 0, every, firstDay, lastDay: lastDay ?? "", sends,
});

const blank = (customerId: string): Typed => ({ customerId, items: [blankItem()], taxed: true, every: "MONTH", firstDay: today(), lastDay: "", sends: false });

function read(books: Books, typed: Typed, before: RepeatingInvoice | undefined): { readonly terms: RepeatingTerms | null; readonly errors: Errors } {
  const { customerId, taxed, every, firstDay, lastDay, sends } = typed;
  const { items, errors: itemErrors } = readItems(books, typed.items);
  const firstError = !isIsoDate(firstDay) ? "Enter a date" : firstDay < today() && firstDay !== before?.firstDay ? "This day has passed" : undefined;
  const lastError = lastDay === "" ? undefined : !isIsoDate(lastDay) ? "Enter a date" : lastDay < firstDay ? "This is before the first day" : undefined;
  const errors: Errors = {
    ...(findById(books.customers, customerId) ? {} : { customerId: "Choose a customer" }), ...(firstError ? { firstDay: firstError } : {}), ...(lastError ? { lastDay: lastError } : {}), items: itemErrors,
  };
  if (errors.customerId || firstError || lastError || !items || !isIsoDate(firstDay)) return { terms: null, errors };
  const terms = { customerId, items, taxBps: taxed ? books.policy.salesTaxBps : 0, every, firstDay, ...(isIsoDate(lastDay) ? { lastDay } : {}), sends };
  if (!nextDay(terms, today())) return { terms: null, errors: { ...errors, lastDay: "No day is left before this one" } };
  return { terms, errors };
}

export function useRepeatingDraft(books: Books, repeating: RepeatingInvoice | undefined, customerId = "") {
  const [typed, setTyped] = useState<Typed>(() => (repeating ? typedFrom(repeating) : blank(customerId)));
  return { typed, ...read(books, typed, repeating), set: (fields: Partial<Typed>) => setTyped((before) => ({ ...before, ...fields })) };
}
