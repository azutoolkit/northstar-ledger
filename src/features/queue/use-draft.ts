"use client";

import { useState } from "react";
import { type AccountCode, isAccountCode } from "@/ledger/accounts";
import type { Books, Proposal, ProposalTerms } from "@/ledger/books";
import { isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import { formatMoney, parseMoney } from "@/ledger/money";

/** What is typed, which may not make sense yet. */
interface Typed {
  readonly amount: string;
  readonly account: AccountCode;
  readonly postingDate: string;
  readonly dueDate: string;
}

export type DraftErrors = Partial<Record<keyof Typed, string>>;

function read(typed: Typed, books: Books): { terms: ProposalTerms | null; errors: DraftErrors } {
  const amount = parseMoney(typed.amount);
  const { account, postingDate, dueDate } = typed;
  const errors: DraftErrors = {
    ...(amount ? {} : { amount: "Enter an amount like 1,250.00" }),
    ...(isIsoDate(postingDate)
      ? isPeriodOpen(books.periods, postingDate)
        ? {}
        : { postingDate: "This date is in a closed period" }
      : { postingDate: "Enter a date" }),
    ...(isIsoDate(dueDate) ? {} : { dueDate: "Enter a date" }),
  };
  const terms = amount && isIsoDate(postingDate) && isIsoDate(dueDate) ? { amount, account, postingDate, dueDate } : null;
  return { terms, errors };
}

const typedFrom = (terms: ProposalTerms): Typed => ({ ...terms, amount: formatMoney(terms.amount) });

export function useDraft(books: Books, proposal: Proposal) {
  const original = typedFrom(proposal);
  const [typed, setTyped] = useState<Typed>({
    amount: original.amount, account: original.account, postingDate: original.postingDate, dueDate: original.dueDate,
  });
  const { terms, errors } = read(typed, books);
  const set = (field: keyof Typed, value: string) =>
    setTyped((current) => (field === "account" ? (isAccountCode(value) ? { ...current, account: value } : current) : { ...current, [field]: value }));
  const changed = !terms || terms.amount !== proposal.amount || terms.account !== proposal.account || terms.postingDate !== proposal.postingDate || terms.dueDate !== proposal.dueDate;
  return { typed, terms, errors, changed, set };
}

export type Draft = ReturnType<typeof useDraft>;
