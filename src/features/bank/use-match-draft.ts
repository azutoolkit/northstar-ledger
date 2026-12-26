"use client";

import { useMemo, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type AccountCode, findAccount } from "@/ledger/accounts";
import { type BankLine, type BankMatch, type ClearingItem, counterpartOf, oppositeOf, shortfallOf, sideOf, sizeOf, waitingItems } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import { combinedLines } from "@/ledger/journal";
import { openRequests } from "@/ledger/deposit-requests";
import { allocate, isPlausibleFee, openCreditsFor, openDepositsFor, openDocuments, paying, payingBack, refunding, returnable, suggestMatch } from "@/ledger/matching";
import { type Cents, ZERO, subtract, sumBy } from "@/ledger/money";
import { waitingPayouts } from "@/ledger/payouts";
import type { BankCommand } from "@/ledger/reconciling";

export type Kind = "clearing" | "payout" | "documents" | "returned" | "refunded" | "paid_back" | "account" | "cancel";

const kindOf = ({ kind }: BankMatch): Kind => (kind === "invoices" || kind === "bills" ? "documents" : kind);

function documentsIn(match: BankMatch | undefined): readonly string[] {
  if (match?.kind === "invoices") return match.allocations.map((allocation) => allocation.invoiceId);
  return match?.kind === "bills" ? match.allocations.map((allocation) => allocation.billId) : [];
}

const toggled = (ids: readonly string[], id: string): readonly string[] => (ids.includes(id) ? ids.filter((other) => other !== id) : [...ids, id]);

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
  const documents = useMemo(() => openDocuments(books, line), [books, line]);

  const counterpart = useMemo(() => counterpartOf(books, line) ?? oppositeOf(books, line), [books, line]);
  const payouts = useMemo(() => waitingPayouts(books).filter(({ amount }) => amount > 0 === line.amount > 0), [books, line]);

  const returns = useMemo(() => returnable(books, line), [books, line]);

  const [kind, setKind] = useState<Kind>(suggested ? kindOf(suggested) : counterpart && line.takesBack ? "cancel" : items.length > 0 ? "clearing" : "account");
  const [itemIds, setItemIds] = useState<readonly string[]>(suggested?.kind === "clearing" ? suggested.itemIds : []);
  const [payoutId, setPayoutId] = useState(suggested?.kind === "payout" ? suggested.payoutId : "");
  const [returnedId, setReturnedId] = useState(suggested?.kind === "returned" ? suggested.paymentId : "");
  const [documentIds, setDocumentIds] = useState(documentsIn(suggested));
  const credits = useMemo(() => openCreditsFor(books, line), [books, line]);
  const [creditIds, setCreditIds] = useState<readonly string[]>(suggested?.kind === "refunded" ? suggested.allocations.map(({ creditId }) => creditId) : []);
  const deposits = useMemo(() => openDepositsFor(books, line), [books, line]);
  const [depositIds, setDepositIds] = useState<readonly string[]>([]);
  const [depositor, setDepositor] = useState("");
  /** Undefined until somebody chooses: then it is the request that fits. */
  const [askedId, setAskedId] = useState<string>();
  const [account, setAccount] = useState<AccountCode | "">(suggested?.kind === "account" ? suggested.account : "");
  const [acceptFee, setAcceptFee] = useState(suggested?.kind === "clearing" && suggested.acceptFee);

  const chosenItems = items.filter((item) => itemIds.includes(item.id));
  const allocations = allocate(documents.filter((document) => documentIds.includes(document.id)), sizeOf(line));

  /** What comes in for no invoice, and may be kept for a customer. */
  const rest = sideOf(line) === "in" ? subtract(sizeOf(line), sumBy(allocations, ({ amount }) => amount)) : ZERO;
  /** What this customer was asked for, where it is this amount. */
  const requests = rest > 0 && depositor !== "" ? openRequests(books, depositor).filter(({ amount }) => amount === rest) : [];
  const requestId = askedId === undefined || (askedId !== "" && !requests.some(({ id }) => id === askedId)) ? (requests[0]?.id ?? "") : askedId;
  const kept = rest > 0 && depositor !== "" ? { customerId: depositor, amount: rest, ...(requestId === "" ? {} : { requestId }) } : undefined;
  const paidBack = allocate(deposits.filter(({ id }) => depositIds.includes(id)), sizeOf(line));

  const refunds = allocate(credits.filter(({ id }) => creditIds.includes(id)), sizeOf(line));

  const match: BankMatch | null = {
    clearing: { kind: "clearing", itemIds: chosenItems.map((item) => item.id), acceptFee } as const,
    payout: payoutId === "" ? null : ({ kind: "payout", payoutId } as const),
    documents: paying(line, allocations, kept),
    returned: returnedId === "" ? null : ({ kind: "returned", paymentId: returnedId } as const),
    refunded: refunding(refunds),
    paid_back: payingBack(paidBack),
    account: account === "" ? null : ({ kind: "account", account } as const),
    cancel: counterpart ? ({ kind: "cancel", lineId: counterpart.id } as const) : null,
  }[kind];
  const chosen = { clearing: chosenItems.length, documents: allocations.length + (kept ? 1 : 0), refunded: refunds.length, paid_back: paidBack.length, payout: 1, returned: 1, account: 1, cancel: 1 }[kind];
  const isEmpty = !match || chosen === 0;
  const command: BankCommand | null = isEmpty ? null : { type: "match_bank_line", lineId: line.id, revision: line.revision, match };
  const result = command && preview(command);
  const entries = result?.ok && result.value.kind === "bank" ? result.value.entries : [];

  return {
    kind, setKind, counterpart, items, payouts, payoutId, setPayoutId, returns, returnedId, setReturnedId, documents, allocations, credits, refunds, creditIds, deposits, paidBack, depositIds, rest, depositor, requests, requestId, setRequestId: setAskedId, itemIds, documentIds, account, acceptFee, setAcceptFee,
    setDepositor: (customerId: string) => {
      setDepositor(customerId);
      setAskedId(undefined);
    },
    toggleItem: (id: string) => setItemIds(toggled(itemIds, id)),
    toggleDocument: (id: string) => setDocumentIds(toggled(documentIds, id)),
    toggleCredit: (id: string) => setCreditIds(toggled(creditIds, id)),
    toggleDeposit: (id: string) => setDepositIds(toggled(depositIds, id)),
    chooseAccount: (code: string) => setAccount(findAccount(books.accounts, code)?.code ?? ""),
    fee: kind === "clearing" ? possibleFee(chosenItems, line) : null,
    reason: suggestion?.reason,
    lines: combinedLines(entries),
    entryCount: entries.length,
    problem: result && !result.ok ? result.error.message : undefined,
    /** Ready to post, or null while something is missing. */
    command: result?.ok ? command : null,
  };
}
