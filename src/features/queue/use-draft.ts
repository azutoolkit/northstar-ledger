"use client";

import { useState } from "react";
import { today } from "@/data/clock";
import { type AccountCode, type Chart, isAccountCode } from "@/ledger/accounts";
import { type Books, type Proposal, type ProposalTerms, isCredit } from "@/ledger/books";
import { isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import { type Cents, ZERO, formatMoney, parseMoney, subtract, sumBy } from "@/ledger/money";
import { type Charge, MOST_PARTS, type Part, sameCharge, settledCharge } from "@/ledger/splitting";

export interface TypedPart {
  /** Stays with its row while others come and go. */
  readonly key: number;
  readonly account: AccountCode;
  readonly amount: string;
}

/** What is typed, which may not make sense yet. */
interface Typed {
  readonly amount: string;
  readonly account: AccountCode;
  readonly postingDate: string;
  readonly dueDate: string;
  /** Empty while one account takes it all. */
  readonly parts: readonly TypedPart[];
}

export type DraftErrors = Partial<Record<keyof Typed, string>>;

function postingDateError(books: Books, date: string): DraftErrors {
  if (!isIsoDate(date)) return { postingDate: "Enter a date" };
  if (date > today()) return { postingDate: "This date is in the future" };
  return isPeriodOpen(books.periods, date) ? {} : { postingDate: "This date is in a closed period" };
}

/** What no part has taken yet. Below zero when they take too much. */
const leftOf = (amount: Cents, parts: readonly TypedPart[]): Cents => subtract(amount, sumBy(parts, (part) => parseMoney(part.amount) ?? ZERO));

function readCharge(accounts: Chart, amount: Cents, { account, parts }: Typed, what: "bill" | "credit"): Charge | string {
  if (parts.length === 0) return { amount, account };
  const split: readonly Part[] = parts.map((part) => ({ account: part.account, amount: parseMoney(part.amount) ?? ZERO }));
  const left = leftOf(amount, parts);
  if (left !== 0) return left > 0 ? `${formatMoney(left)} is left to assign` : `${formatMoney(subtract(ZERO, left))} too much is assigned`;
  const charge = settledCharge(accounts, { amount, account, split }, what);
  return charge.ok ? charge.value : charge.error.message;
}

function read(typed: Typed, books: Books, what: "bill" | "credit"): { terms: ProposalTerms | null; errors: DraftErrors } {
  const amount = parseMoney(typed.amount);
  const { postingDate, dueDate } = typed;
  const charge = amount ? readCharge(books.accounts, amount, typed, what) : null;
  const errors: DraftErrors = {
    ...(amount ? {} : { amount: "Enter an amount like 1,250.00" }),
    ...(typeof charge === "string" ? { parts: charge } : {}),
    ...postingDateError(books, postingDate),
    ...(isIsoDate(dueDate) ? {} : { dueDate: "Enter a date" }),
  };
  const terms = charge && typeof charge !== "string" && isIsoDate(postingDate) && isIsoDate(dueDate) ? { ...charge, postingDate, dueDate } : null;
  return { terms, errors };
}

const typedFrom = ({ amount, account, postingDate, dueDate, split = [] }: ProposalTerms): Typed => ({
  amount: formatMoney(amount), account, postingDate, dueDate,
  parts: split.map((part, key) => ({ key, account: part.account, amount: formatMoney(part.amount) })),
});

const nextKey = (parts: readonly TypedPart[]): number => Math.max(-1, ...parts.map(({ key }) => key)) + 1;

export function useDraft(books: Books, proposal: Proposal) {
  const [typed, setTyped] = useState<Typed>(() => typedFrom(proposal));
  const what: "bill" | "credit" = isCredit(proposal) ? "credit" : "bill";
  const { terms, errors } = read(typed, books, what);
  const set = (field: Exclude<keyof Typed, "parts">, value: string) =>
    setTyped((current) => (field === "account" ? (isAccountCode(value) ? { ...current, account: value } : current) : { ...current, [field]: value }));

  const setPart = (key: number, change: Partial<Omit<TypedPart, "key">>) =>
    setTyped((current) => ({ ...current, parts: current.parts.map((part) => (part.key === key ? { ...part, ...change } : part)) }));
  /** The first time, everything is on the account it had. After that, a new part starts with what is left. */
  const addPart = () =>
    setTyped((current) => {
      const { account, amount, parts } = current;
      if (parts.length === 0) return { ...current, parts: [{ key: 0, account, amount }, { key: 1, account, amount: "" }] };
      const left = leftOf(parseMoney(amount) ?? ZERO, parts);
      return { ...current, parts: [...parts, { key: nextKey(parts), account, amount: left > 0 ? formatMoney(left) : "" }] };
    });
  /** With one part left, that account takes it all again. */
  const removePart = (key: number) =>
    setTyped((current) => {
      const parts = current.parts.filter((part) => part.key !== key);
      const [only, second] = parts;
      return only && !second ? { ...current, account: only.account, parts: [] } : { ...current, parts };
    });

  const changed = !terms || !sameCharge(terms, proposal) || terms.postingDate !== proposal.postingDate || terms.dueDate !== proposal.dueDate;
  return { what, typed, terms, errors, changed, set, setPart, addPart, removePart, mayAddPart: typed.parts.length < MOST_PARTS };
}

export type Draft = ReturnType<typeof useDraft>;
