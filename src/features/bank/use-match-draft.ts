"use client";

import { useMemo, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { ACCOUNTS, type AccountCode } from "@/ledger/accounts";
import { type BankLine, type BankMatch, type ClearingItem, shortfallOf, sideOf, sizeOf, waitingItems } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import { type Invoice, invoiceDue } from "@/ledger/invoices";
import { combinedLines } from "@/ledger/journal";
import { isPlausibleFee, suggestMatch } from "@/ledger/matching";
import { type Cents, cents, subtract, sumBy } from "@/ledger/money";
import type { BankCommand } from "@/ledger/reconciling";

export type Kind = BankMatch["kind"];

const toggled = (ids: readonly string[], id: string): readonly string[] => (ids.includes(id) ? ids.filter((other) => other !== id) : [...ids, id]);

/** Spreads the deposit over the chosen invoices, the one due first first. */
function allocate(invoices: readonly Invoice[], total: Cents): Extract<BankMatch, { kind: "invoices" }>["allocations"] {
  let left: number = total;
  return invoices.flatMap((invoice) => {
    const amount = cents(Math.min(left, invoiceDue(invoice)));
    left -= amount;
    return amount > 0 ? [{ invoiceId: invoice.id, amount }] : [];
  });
}

/** What the bank kept, when the payments chosen are short by little enough to be a fee. */
function possibleFee(items: readonly ClearingItem[], line: BankLine): Cents | null {
  const gross = sumBy(items, (item) => item.amount);
  const missing = items.length > 0 && sideOf(line) === "in" && shortfallOf(items, line) > 0;
  const fee = subtract(gross, sizeOf(line));
  return missing && isPlausibleFee(fee, gross) ? fee : null;
}

/** The answer being put together for one bank line. It starts as the suggestion, and is checked by the real rules. */
export function useMatchDraft(books: Books, line: BankLine) {
  const { preview } = useLedger();
  const suggestion = useMemo(() => suggestMatch(books, line), [books, line]);
  const [suggested] = useState(suggestion?.match);

  const items = useMemo(() => waitingItems(books).filter((item) => item.side === sideOf(line)), [books, line]);
  const invoices = useMemo(
    () =>
      sideOf(line) === "in"
        ? books.invoices.filter((invoice) => invoiceDue(invoice) > 0 && invoice.issueDate <= line.on).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate))
        : [],
    [books.invoices, line],
  );

  const [kind, setKind] = useState<Kind>(suggested?.kind ?? (items.length > 0 ? "clearing" : "account"));
  const [itemIds, setItemIds] = useState<readonly string[]>(suggested?.kind === "clearing" ? suggested.itemIds : []);
  const [invoiceIds, setInvoiceIds] = useState<readonly string[]>(
    suggested?.kind === "invoices" ? suggested.allocations.map((allocation) => allocation.invoiceId) : [],
  );
  const [account, setAccount] = useState<AccountCode | "">(suggested?.kind === "account" ? suggested.account : "");
  const [acceptFee, setAcceptFee] = useState(suggested?.kind === "clearing" && suggested.acceptFee);

  const chosenItems = items.filter((item) => itemIds.includes(item.id));
  const allocations = allocate(invoices.filter((invoice) => invoiceIds.includes(invoice.id)), sizeOf(line));

  const match: BankMatch | null = {
    clearing: { kind: "clearing", itemIds: chosenItems.map((item) => item.id), acceptFee } as const,
    invoices: { kind: "invoices", allocations } as const,
    account: account === "" ? null : ({ kind: "account", account } as const),
  }[kind];
  const isEmpty = !match || (match.kind === "clearing" && chosenItems.length === 0) || (match.kind === "invoices" && allocations.length === 0);
  const command: BankCommand | null = isEmpty ? null : { type: "match_bank_line", lineId: line.id, revision: line.revision, match };
  const result = command && preview(command);
  const entries = result?.ok && result.value.kind === "bank" ? result.value.entries : [];

  return {
    kind, setKind, items, invoices, allocations, itemIds, invoiceIds, account, acceptFee, setAcceptFee,
    toggleItem: (id: string) => setItemIds(toggled(itemIds, id)),
    toggleInvoice: (id: string) => setInvoiceIds(toggled(invoiceIds, id)),
    chooseAccount: (code: string) => setAccount(ACCOUNTS.find((candidate) => candidate.code === code)?.code ?? ""),
    fee: kind === "clearing" ? possibleFee(chosenItems, line) : null,
    reason: suggestion?.reason,
    lines: combinedLines(entries),
    entryCount: entries.length,
    problem: result && !result.ok ? result.error.message : undefined,
    /** Ready to post, or null while something is missing. */
    command: result?.ok ? command : null,
  };
}
