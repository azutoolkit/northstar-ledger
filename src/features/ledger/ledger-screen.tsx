"use client";

import { ChevronDown, X } from "lucide-react";
import { useCallback, useMemo, useState } from "react";
import { ACCOUNTS, type AccountCode, accountOf } from "@/ledger/accounts";
import type { Books } from "@/ledger/books";
import { type JournalEntry, balanceOf } from "@/ledger/journal";
import { useActions } from "@/features/command/actions";
import { Money } from "@/features/shared/money";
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
  const [account, setAccount] = useState<AccountCode | null>(null);
  return (
    <Page title="Ledger" aside={<AccountFilter account={account} onChange={setAccount} />}>
      {(books) => <Journal books={books} account={account} />}
    </Page>
  );
}

function Journal({ books, account }: { readonly books: Books; readonly account: AccountCode | null }) {
  const { id: openId, open, close } = useOpenItem("entry");
  const [expanded, setExpanded] = useState<ReadonlySet<string>>(new Set());
  const entries = useMemo(
    () =>
      books.journal
        .filter((entry) => !account || entry.lines.some((line) => line.account === account))
        .toSorted((a, b) => b.postingDate.localeCompare(a.postingDate) || b.number - a.number),
    [books.journal, account],
  );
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
          <Money amount={balanceOf(books.journal, account)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">{accountOf(account).name} balance</p>
        </div>
      )}
      {entries.length === 0 && <EmptyState title="Nothing posted here yet">No entry has touched this account.</EmptyState>}
      {byMonth(entries).map(([month, group]) => (
        <section key={month} className="not-first:mt-9">
          <h2 className="mb-1.5 px-3 font-medium">{month}</h2>
          <ul>
            {group.map((entry) => (
              <EntryRow
                key={entry.id}
                ref={register(entry.id)}
                entry={entry}
                effect={account ? balanceOf([entry], account) : null}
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
      <EntryDrawer books={books} id={openId} onOpen={open} onClose={close} onClosed={restore} />
    </>
  );
}

interface AccountFilterProps {
  readonly account: AccountCode | null;
  readonly onChange: (account: AccountCode | null) => void;
}

function AccountFilter({ account, onChange }: AccountFilterProps) {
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
            {account ? accountOf(account).name : "All accounts"}
            <ChevronDown aria-hidden className="size-4 text-muted" />
          </button>
        }
      >
        {(closePopover) => (
          <ul>
            {ACCOUNTS.map(({ code, name }) => (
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
