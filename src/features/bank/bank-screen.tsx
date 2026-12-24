"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { CALLED } from "@/data/connections";
import { useConnectedBank } from "@/data/use-connections";
import { type HistoryState, useHistory, useOpened } from "@/data/use-ledger";
import { type BankLine, cashBalance, netOf, unmatchedLines, waitingItems } from "@/ledger/bank";
import { type Books, findById } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { suggestMatch } from "@/ledger/matching";
import { cents, subtract } from "@/ledger/money";
import { type Movement, SERVICE_NAMES, isUndecided, movementLabel, payoutDetail, undecidedMovements, waitingPayouts } from "@/ledger/payouts";
import { useActions } from "@/features/command/actions";
import { DocumentRow } from "@/features/shared/document-row";
import { Group } from "@/features/shared/group";
import { dateTime, dayLabel } from "@/features/shared/format";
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
import { movementStory } from "./describe";
import { LineMatcher } from "./line-matcher";
import { MatchedLine } from "./matched-line";
import { MovementDetails } from "./movement-details";
import { PayoutDetails } from "./payout-details";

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

/** What the drawer can show. The address calls them by these names. */
type Kind = "line" | "payout" | "movement";

interface Row {
  readonly kind: Kind;
  readonly id: string;
  readonly title: string;
  readonly detail: string;
  readonly amount: BankLine["amount"];
  readonly on: BankLine["on"];
  /** Where it leads, when that is another screen. */
  readonly href?: string;
}

/** Only this list goes back further than the work that is open. */
const MATCHED: History = { list: "bankLines" };

const movementRow = (books: Books, movement: Movement, detail: string): Row => ({
  kind: "movement", id: movement.id, title: movementLabel(books, movement), detail, amount: movement.amount, on: movement.on,
});

function rowsFor(books: Books, filter: Filter, past: HistoryState): readonly Row[] {
  if (filter === "waiting") {
    const payouts = waitingPayouts(books).map((payout) => ({
      kind: "payout" as const, id: payout.id, title: `${SERVICE_NAMES[payout.service]} payout`, detail: payoutDetail(books, payout), amount: payout.amount, on: payout.on,
    }));
    // Explained, and not sent to the bank yet.
    const moved = books.movements.filter((one) => one.payoutId === undefined && one.bankLineId === undefined && one.amount !== 0 && !isUndecided(one));
    const items = waitingItems(books).map((item) => ({
      kind: "line" as const, id: item.entryId, href: `/ledger?entry=${item.entryId}`, title: item.name, detail: item.detail, amount: item.side === "in" ? netOf(item) : cents(-item.amount), on: item.on,
    }));
    return [...items, ...payouts, ...moved.map((one) => movementRow(books, one, `Waits for a payout of ${SERVICE_NAMES[one.service]}`))].toSorted((a, b) => a.on.localeCompare(b.on));
  }
  const lines = filter === "open" ? unmatchedLines(books) : past.hasArrived ? rowsOf(books, { list: "bankLines" }, past.end) : [];
  return lines.map((line) => ({
    kind: "line", id: line.id, title: line.description, amount: line.amount, on: line.on,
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
  const { name, id: openId, open, close } = useOpenItem<Kind>("line", "payout", "movement");
  const past = useHistory(filter === "matched" ? MATCHED : null);
  const rows = useMemo(() => rowsFor(books, filter, past), [books, filter, past]);
  const undecided = useMemo(() => (filter === "open" ? undecidedMovements(books).map((one) => movementRow(books, one, movementStory(one))) : []), [books, filter]);
  const ids = useMemo(() => [...undecided, ...rows].map((row) => row.id), [undecided, rows]);
  const show = useCallback(
    (id: string) => {
      const row = [...undecided, ...rows].find((candidate) => candidate.id === id);
      if (row?.href) router.push(row.href);
      else if (row) open(row.id, row.kind);
    },
    [undecided, rows, open, router],
  );
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? show : undefined);
  useActions(actions);
  const [emptyTitle, emptyText] = EMPTY[filter];

  const list = (shown: readonly Row[]) => (
    <ul>
      {shown.map((row) => (
        <li key={row.id} className="border-b last:border-b-0">
          <DocumentRow
            ref={register(row.id)}
            title={row.title}
            detail={row.detail}
            amount={row.amount}
            status={<time dateTime={row.on} className="text-muted">{dayLabel(row.on)}</time>}
            voided={false}
            isOpen={openId === row.id}
            onOpen={() => show(row.id)}
            onFocus={() => remember(row.id)}
          />
        </li>
      ))}
    </ul>
  );
  const empty = <EmptyState title={emptyTitle}>{emptyText}</EmptyState>;

  return (
    <>
      {filter === "open" && <Agreement books={books} />}
      {undecided.length > 0 ? (
        <div className="space-y-10">
          <Group title="Needs attention">{list(undecided)}</Group>
          <Group title="From the bank">{rows.length === 0 ? <p className="px-3 text-muted">Every line is matched.</p> : list(rows)}</Group>
        </div>
      ) : !past.hasArrived ? null : rows.length === 0 ? empty : list(rows)}
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        <Details books={books} kind={name ?? "line"} id={openId} onDone={close} />
      </Drawer>
    </>
  );
}

interface DetailsProps {
  readonly books: Books;
  readonly kind: Kind;
  readonly id: string | null;
  readonly onDone: () => void;
}

function Details({ books, kind, id, onDone }: DetailsProps) {
  const lineId = kind === "line" ? id : null;
  const state = useOpened("bankLines", lineId);
  if (kind === "payout") {
    const payout = id === null ? undefined : findById(books.payouts, id);
    return payout ? <PayoutDetails books={books} payout={payout} /> : <Missing state="ready" title="This payout is not on the way">It may be matched already.</Missing>;
  }
  if (kind === "movement") {
    const movement = id === null ? undefined : findById(books.movements, id);
    return movement
      ? <MovementDetails key={`${movement.id}-${movement.revision}`} books={books} movement={movement} onDone={onDone} />
      : <Missing state="ready" title="Nothing waits here">It may be matched to the bank already.</Missing>;
  }
  const line = lineId === null ? undefined : findById(books.bankLines, lineId);
  return line ? <LineDetails books={books} line={line} onDone={onDone} /> : <Missing state={state} title="This bank line does not exist" />;
}

/** What the bank holds, and how far the ledger is from it. */
function Agreement({ books }: { readonly books: Books }) {
  const bank = books.bankBalance;
  const gap = subtract(bank, cashBalance(books));
  const agrees = !books.matching && unmatchedLines(books).length === 0;
  const { service, balance, workedAt } = useConnectedBank() ?? {};
  const ahead = balance === undefined ? null : subtract(balance, bank);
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
      {/* A bank may count what it does not list yet, so this is only for people to know. */}
      {service && balance !== undefined && ahead !== null && workedAt && (
        <p className="mt-1 text-pretty text-muted">
          {CALLED[service].replace(/^y/, "Y")} said <Money amount={balance} /> on {dateTime(workedAt)}
          {ahead === 0 ? ", the same as its lines here" : <>, <Money amount={cents(Math.abs(ahead))} /> {ahead > 0 ? "more" : "less"} than its lines here</>}
        </p>
      )}
    </div>
  );
}

function LineDetails({ books, line, onDone }: { readonly books: Books; readonly line: BankLine; readonly onDone: () => void }) {
  const key = `${line.id}-${line.revision}`;
  return line.match ? <MatchedLine key={key} books={books} line={line} match={line.match} /> : <LineMatcher key={key} books={books} line={line} onDone={onDone} />;
}
