"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { useMemo, useState } from "react";
import { type HistoryState, useHistory, useOpened } from "@/data/use-ledger";
import { type BankLine, cashBalance, netOf, unmatchedLines, waitingItems } from "@/ledger/bank";
import { type Books, findById } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { suggestMatch } from "@/ledger/matching";
import { cents, subtract } from "@/ledger/money";
import { SERVICE_NAMES, payoutDetail, waitingPayouts } from "@/ledger/payouts";
import { useActions } from "@/features/command/actions";
import { DocumentRow } from "@/features/shared/document-row";
import { dayLabel } from "@/features/shared/format";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { More } from "@/features/shared/more";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Segmented } from "@/ui/field";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { ImportStatement } from "./import-statement";
import { LineMatcher } from "./line-matcher";
import { MatchedLine } from "./matched-line";

type Filter = "open" | "waiting" | "matched";

const FILTERS = [
  { value: "open", label: "To match" },
  { value: "waiting", label: "On the way" },
  { value: "matched", label: "Matched" },
] as const satisfies readonly { value: Filter; label: string }[];

const EMPTY: Readonly<Record<Filter, readonly [title: string, text: string]>> = {
  open: ["Everything is matched", "Every line from the bank is explained in the ledger."],
  waiting: ["Nothing is on the way", "Every payment in the books has reached the bank."],
  matched: ["Nothing matched yet", "Bank lines appear here once they are explained."],
};

interface Row {
  readonly id: string;
  readonly title: string;
  readonly detail: string;
  readonly amount: BankLine["amount"];
  readonly on: BankLine["on"];
  /** Where it leads, when that is not a bank line. */
  readonly href?: string;
}

/** Only this list goes back further than the work that is open. */
const MATCHED: History = { list: "bankLines" };

function rowsFor(books: Books, filter: Filter, past: HistoryState): readonly Row[] {
  if (filter === "waiting") {
    const payouts = waitingPayouts(books).map((payout) => ({
      id: payout.id, title: `${SERVICE_NAMES[payout.service]} payout`, detail: payoutDetail(books, payout), amount: payout.amount, on: payout.on, href: "/bank",
    }));
    const items = waitingItems(books).map((item) => ({
      id: item.entryId, href: `/ledger?entry=${item.entryId}`, title: item.name, detail: item.detail, amount: item.side === "in" ? netOf(item) : cents(-item.amount), on: item.on,
    }));
    return [...items, ...payouts].toSorted((a, b) => a.on.localeCompare(b.on));
  }
  const lines = filter === "open" ? unmatchedLines(books) : past.hasArrived ? rowsOf(books, { list: "bankLines" }, past.end) : [];
  return lines.map((line) => ({
    id: line.id, title: line.description, amount: line.amount, on: line.on,
    detail: filter === "open" ? (suggestMatch(books, line)?.reason ?? "Nothing explains this yet") : line.amount > 0 ? "Money in" : "Money out",
  }));
}

export function BankScreen() {
  // A link can ask for one of the lists.
  const asked = useSearchParams().get("show");
  const [filter, setFilter] = useState<Filter>(FILTERS.find(({ value }) => value === asked)?.value ?? "open");
  return (
    <Page
      title="Bank"
      aside={
        <div className="flex flex-wrap items-center gap-3">
          <Segmented label="Show bank lines" value={filter} options={FILTERS} onChange={setFilter} />
          <ImportStatement />
        </div>
      }
    >
      {(books) => <Bank books={books} filter={filter} />}
    </Page>
  );
}

function Bank({ books, filter }: { readonly books: Books; readonly filter: Filter }) {
  const router = useRouter();
  const { id: openId, open, close } = useOpenItem("line");
  const state = useOpened("bankLines", openId);
  const line = openId ? findById(books.bankLines, openId) : undefined;
  const past = useHistory(filter === "matched" ? MATCHED : null);
  const rows = useMemo(() => rowsFor(books, filter, past), [books, filter, past]);
  const ids = useMemo(() => rows.map((row) => row.id), [rows]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);
  const [emptyTitle, emptyText] = EMPTY[filter];

  return (
    <>
      {filter === "open" && <Agreement books={books} />}
      {!past.hasArrived ? null : rows.length === 0 ? (
        <EmptyState title={emptyTitle}>{emptyText}</EmptyState>
      ) : (
        <ul>
          {rows.map((row) => (
            <li key={row.id} className="border-b last:border-b-0">
              <DocumentRow
                ref={register(row.id)}
                title={row.title}
                detail={row.detail}
                amount={row.amount}
                status={<time dateTime={row.on} className="text-muted">{dayLabel(row.on)}</time>}
                voided={false}
                isOpen={openId === row.id}
                onOpen={() => (row.href ? router.push(row.href) : open(row.id))}
                onFocus={() => remember(row.id)}
              />
            </li>
          ))}
        </ul>
      )}
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {line ? <LineDetails books={books} line={line} onDone={close} /> : <Missing state={state} title="This bank line does not exist" />}
      </Drawer>
    </>
  );
}

/** What the bank holds, and how far the ledger is from it. */
function Agreement({ books }: { readonly books: Books }) {
  const bank = books.bankBalance;
  const gap = subtract(bank, cashBalance(books));
  const agrees = !books.matching && unmatchedLines(books).length === 0;
  return (
    <div className="mb-8 px-3">
      <span className="relative inline-block pb-1.5">
        <Money amount={bank} className="text-figure font-medium" />
        {agrees && <span aria-hidden className="absolute inset-x-0 bottom-0 h-1 border-y border-accent" />}
      </span>
      <p className="mt-1 text-muted">
        In the bank
        {books.matching ? ". Looking for matches" : agrees ? ", and the ledger agrees" : gap === 0 ? ". What is left to match adds up to zero" : <>, <Money amount={cents(Math.abs(gap))} /> {gap > 0 ? "more" : "less"} than the ledger</>}
      </p>
    </div>
  );
}

function LineDetails({ books, line, onDone }: { readonly books: Books; readonly line: BankLine; readonly onDone: () => void }) {
  const key = `${line.id}-${line.revision}`;
  return line.match ? <MatchedLine key={key} books={books} line={line} match={line.match} /> : <LineMatcher key={key} books={books} line={line} onDone={onDone} />;
}
