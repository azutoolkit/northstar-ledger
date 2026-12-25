"use client";

import { ChevronDown, X } from "lucide-react";
import { useSearchParams } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { useHistory, useChart } from "@/data/use-ledger";
import { type AccountCode, accountName, isAccountCode } from "@/ledger/accounts";
import type { Books } from "@/ledger/books";
import { rowsOf } from "@/ledger/history";
import { type JournalEntry, balanceOf, effectOn } from "@/ledger/journal";
import { useActions } from "@/features/command/actions";
import { Money } from "@/features/shared/money";
import { More } from "@/features/shared/more";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { IconButton } from "@/ui/button";
import { Popover } from "@/ui/popover";
import { EmptyState } from "@/ui/states";
import { EntryDrawer } from "./entry-drawer";
import { EntryRow } from "./entry-row";

const monthOf = new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: "UTC" });

function byMonth(entries: readonly JournalEntry[]): readonly (readonly [string, readonly JournalEntry[]])[] {
  return [...Map.groupBy(entries, (entry) => monthOf.format(new Date(entry.postingDate)))];
}

export function LedgerScreen() {
  // A link can ask for one account.
  const asked = useSearchParams().get("account") ?? "";
  const [account, setAccount] = useState<AccountCode | null>(isAccountCode(asked) ? asked : null);
  return (
    <Page title="Ledger" aside={<AccountFilter account={account} onChange={setAccount} />}>
      {(books) => <Journal books={books} account={account} />}
    </Page>
  );
}

function Journal({ books, account }: { readonly books: Books; readonly account: AccountCode | null }) {
  const { id: openId, open, close } = useOpenItem("entry");
  const [expanded, setExpanded] = useState<ReadonlySet<string>>(new Set());
  const history = useMemo(() => ({ list: "entries" as const, ...(account ? { account } : {}) }), [account]);
  const past = useHistory(history);
  // Entries of open work may be known from long ago. They wait until the list has come that far.
  const entries = useMemo(() => (past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const reversed = useMemo(() => new Set(books.journal.map((entry) => entry.reversesId)), [books.journal]);
  const ids = useMemo(() => entries.map((entry) => entry.id), [entries]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);

  const toggle = useCallback((id: string) => {
    setExpanded((current) => {
      const next = new Set(current);
      if (!next.delete(id)) next.add(id);
      return next;
    });
  }, []);

  return (
    <>
      {account && (
        <div className="mb-8 px-3">
          <Money amount={balanceOf(books, account)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">{accountName(books.accounts, account)} balance</p>
        </div>
      )}
      {past.hasArrived && entries.length === 0 && <EmptyState title="Nothing posted here yet">No entry has touched this account.</EmptyState>}
      {byMonth(entries).map(([month, group]) => (
        <section key={month} className="not-first:mt-9">
          <h2 className="mb-1.5 px-3 font-medium">{month}</h2>
          <ul>
            {group.map((entry) => (
              <EntryRow
                key={entry.id}
                ref={register(entry.id)}
                entry={entry}
                effect={account ? effectOn(account, entry) : null}
                isReversed={reversed.has(entry.id)}
                isExpanded={expanded.has(entry.id)}
                onToggle={() => toggle(entry.id)}
                onOpen={() => {
                  remember(entry.id);
                  open(entry.id);
                }}
                onFocus={() => remember(entry.id)}
              />
            ))}
          </ul>
        </section>
      ))}
      <More past={past} />
      <EntryDrawer books={books} id={openId} onOpen={open} onClose={close} onClosed={restore} />
    </>
  );
}

interface AccountFilterProps {
  readonly account: AccountCode | null;
  readonly onChange: (account: AccountCode | null) => void;
}

function AccountFilter({ account, onChange }: AccountFilterProps) {
  const accounts = useChart();
  return (
    <div className="flex items-center gap-1">
      {account && (
        <IconButton label="Show all accounts" onClick={() => onChange(null)}>
          <X className="size-4" />
        </IconButton>
      )}
      <Popover
        label="Filter by account"
        align="end"
        trigger={
          <button type="button" className="inline-flex h-9 items-center gap-2 rounded-lg border border-line-strong bg-surface px-3 font-medium transition hover:bg-selected active:scale-[0.97]">
            {account ? accountName(accounts, account) : "All accounts"}
            <ChevronDown aria-hidden className="size-4 text-muted" />
          </button>
        }
      >
        {(closePopover) => (
          <ul>
            {accounts.map(({ code, name }) => (
              <li key={code}>
                <button
                  type="button"
                  aria-pressed={code === account}
                  onClick={() => {
                    onChange(code);
                    closePopover();
                  }}
                  className="flex h-9 w-full items-center gap-3 rounded-lg px-2.5 text-left transition hover:bg-selected aria-pressed:bg-selected"
                >
                  <span className="figures text-muted">{code}</span>
                  {name}
                </button>
              </li>
            ))}
          </ul>
        )}
      </Popover>
    </div>
  );
}
