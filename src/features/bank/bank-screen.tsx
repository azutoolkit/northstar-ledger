"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { useMemo, useState } from "react";
import { type BankLine, bankBalance, cashBalance, netOf, unmatchedLines, waitingItems } from "@/ledger/bank";
import { type Books, findById } from "@/ledger/books";
import { suggestMatch } from "@/ledger/matching";
import { cents, subtract } from "@/ledger/money";
import { useActions } from "@/features/command/actions";
import { DocumentRow } from "@/features/shared/document-row";
import { dayLabel } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Segmented } from "@/ui/field";
import { Drawer, DrawerLayout } from "@/ui/sheet";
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
}

function rowsFor(books: Books, filter: Filter): readonly Row[] {
  if (filter === "waiting") {
    return waitingItems(books).map((item) => ({
      id: item.entryId, title: item.name, detail: item.detail, amount: item.side === "in" ? netOf(item) : cents(-item.amount), on: item.on,
    }));
  }
  const lines = filter === "open" ? unmatchedLines(books) : books.bankLines.filter((line) => line.match).toReversed();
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
  const rows = useMemo(() => rowsFor(books, filter), [books, filter]);
  const ids = useMemo(() => rows.map((row) => row.id), [rows]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);
  const [emptyTitle, emptyText] = EMPTY[filter];

  return (
    <>
      {filter === "open" && <Agreement books={books} />}
      {rows.length === 0 ? (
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
                onOpen={() => (filter === "waiting" ? router.push(`/ledger?entry=${row.id}`) : open(row.id))}
                onFocus={() => remember(row.id)}
              />
            </li>
          ))}
        </ul>
      )}
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {openId && <LineDetails books={books} line={findById(books.bankLines, openId)} onDone={close} />}
      </Drawer>
    </>
  );
}

/** What the bank holds, and how far the ledger is from it. */
function Agreement({ books }: { readonly books: Books }) {
  const bank = bankBalance(books);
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

function LineDetails({ books, line, onDone }: { readonly books: Books; readonly line: BankLine | undefined; readonly onDone: () => void }) {
  if (!line) {
    return (
      <DrawerLayout title="Not found">
        <EmptyState title="This bank line does not exist">The link may come from other sample data.</EmptyState>
      </DrawerLayout>
    );
  }
  const key = `${line.id}-${line.revision}`;
  return line.match ? <MatchedLine key={key} books={books} line={line} match={line.match} /> : <LineMatcher key={key} books={books} line={line} onDone={onDone} />;
}
