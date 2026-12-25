"use client";

import { Command } from "cmdk";
import { useRouter } from "next/navigation";
import { type KeyboardEvent, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { useSearch } from "@/data/use-search";
import { type Books, type Slice, customerName, vendorName } from "@/ledger/books";
import { invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { newestFirst, placeOfBill, placeOfCredit, placeOfEntry, placeOfInvoice, placeOfLine, placeOfProposal } from "@/ledger/order";
import { totalDebit } from "@/ledger/journal";
import { shortDate } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Kbd } from "@/ui/kbd";
import { Modal } from "@/ui/sheet";
import { type Action, useActionRegistry } from "./actions";

const MOVES = new Set(["row-next", "row-previous"]);
const GROUP_ORDER = ["Here", "Go to", "Settings"] as const satisfies readonly Action["group"][];

interface CommandPaletteProps {
  readonly open: boolean;
  readonly onClose: () => void;
  /** Gives focus back to where it was, so an action finds the row it was meant for. */
  readonly returnFocus: () => void;
}

export function CommandPalette({ open, onClose, returnFocus }: CommandPaletteProps) {
  const chosen = useRef<(() => void) | null>(null);
  const onClosed = () => {
    returnFocus();
    chosen.current?.();
    chosen.current = null;
  };
  return (
    <Modal open={open} title="Command palette" titleHidden onClose={onClose} onClosed={onClosed}>
      <Palette
        onChoose={(run) => {
          chosen.current = run;
          onClose();
        }}
      />
    </Modal>
  );
}

interface Hit {
  readonly id: string;
  readonly title: string;
  readonly detail: ReactNode;
  readonly href: string;
}

/** What was found, as lines of the palette, the newest of each kind first. */
function hitsIn(found: Slice, books: Books): readonly Hit[] {
  const proposals = newestFirst(found.proposals, placeOfProposal).map((proposal): Hit => ({
    id: proposal.id, title: `${vendorName(books, proposal.vendorId)}, ${proposal.billNumber}, in the queue`,
    detail: <Money amount={proposal.amount} />, href: `/?proposal=${proposal.id}`,
  }));
  const bills = newestFirst(found.bills, placeOfBill).map((bill): Hit => ({
    id: bill.id, title: `${vendorName(books, bill.vendorId)}, bill ${bill.number}`,
    detail: <Money amount={bill.amount} />, href: `/bills?bill=${bill.id}`,
  }));
  const credits = newestFirst(found.vendorCredits, placeOfCredit).map((credit): Hit => ({
    id: credit.id, title: `${vendorName(books, credit.vendorId)}, credit ${credit.number}`,
    detail: <Money amount={credit.amount} />, href: `/bills?credit=${credit.id}`,
  }));
  const invoices = newestFirst(found.invoices, placeOfInvoice).map((invoice): Hit => ({
    id: invoice.id, title: `${customerName(books, invoice.customerId)}, ${invoiceLabel(invoice).toLowerCase()}`,
    detail: <Money amount={invoiceTotal(invoice)} />, href: `/invoices?invoice=${invoice.id}`,
  }));
  const bankLines = newestFirst(found.bankLines, placeOfLine).map((line): Hit => ({
    id: line.id, title: `Bank, ${line.description}, ${shortDate(line.on)}`,
    detail: <Money amount={line.amount} />, href: `/bank?line=${line.id}`,
  }));
  const entries = newestFirst(found.journal, placeOfEntry).map((entry): Hit => ({
    id: entry.id, title: `Entry ${entry.number}, ${entry.description}`,
    detail: <Money amount={totalDebit(entry.lines)} />, href: `/ledger?entry=${entry.id}`,
  }));
  return [...proposals, ...bills, ...credits, ...invoices, ...bankLines, ...entries];
}

function Palette({ onChoose }: { readonly onChoose: (run: () => void) => void }) {
  const registry = useActionRegistry();
  const router = useRouter();
  const { books } = useLedger();
  const [text, setText] = useState("");
  // Read once: what could be done when the palette opened.
  const [actions] = useState(() => registry.current().filter((action) => !MOVES.has(action.id) && action.isReady?.() !== false));
  const wanted = text.trim().toLowerCase();
  const matching = actions.filter((action) => action.label.toLowerCase().includes(wanted));
  const { found, state } = useSearch(text);
  const hits = useMemo(() => (books ? hitsIn(found, books) : []), [books, found]);
  const goTo = useCallback((hit: Hit) => onChoose(() => router.push(hit.href)), [onChoose, router]);

  // Enter can come before the answer does. It is kept for what was typed, not spent on what was found before.
  const [isWaiting, setWaiting] = useState(false);
  const chooseWhenFound = (event: KeyboardEvent) => {
    if (event.key !== "Enter" || state !== "searching" || (hits.length === 0 && matching.length > 0)) return;
    event.preventDefault();
    event.stopPropagation();
    setWaiting(true);
  };
  const [first] = hits;
  useEffect(() => {
    if (isWaiting && state === "ready" && first) goTo(first);
  }, [isWaiting, state, first, goTo]);

  const groups = GROUP_ORDER.map((group) => [group, matching.filter((action) => action.group === group)] as const).filter(([, items]) => items.length > 0);

  return (
    <Command label="Command palette" shouldFilter={false} loop onKeyDownCapture={chooseWhenFound} className="flex max-h-[inherit] flex-col">
      <Command.Input
        data-autofocus
        value={text}
        onValueChange={(next) => {
          setWaiting(false);
          setText(next);
        }}
        placeholder="Search or type a command"
        className="h-13 w-full shrink-0 border-b bg-transparent px-5 text-base outline-none placeholder:text-muted"
      />
      <Command.List className="overflow-y-auto overscroll-contain p-1.5">
        <Command.Empty className="px-4 py-10 text-center text-muted">{state === "searching" ? "Searching" : state === "failed" ? "The ledger could not be reached" : `Nothing matches “${text}”`}</Command.Empty>
        {hits.length > 0 && (
          <PaletteGroup heading="Found">
            {hits.map((hit) => (
              <PaletteItem key={hit.id} value={hit.id} onSelect={() => goTo(hit)}>
                <span className="truncate">{hit.title}</span>
                {hit.detail}
              </PaletteItem>
            ))}
          </PaletteGroup>
        )}
        {groups.map(([group, items]) => (
          <PaletteGroup key={group} heading={group}>
            {items.map((action) => (
              <PaletteItem key={action.id} value={action.id} onSelect={() => onChoose(action.run)}>
                {action.label}
                {action.shortcut && <Kbd>{action.shortcut}</Kbd>}
              </PaletteItem>
            ))}
          </PaletteGroup>
        ))}
      </Command.List>
    </Command>
  );
}

function PaletteGroup({ heading, children }: { readonly heading: string; readonly children: ReactNode }) {
  return (
    <Command.Group heading={heading} className="[&_[cmdk-group-heading]]:px-3.5 [&_[cmdk-group-heading]]:pt-3 [&_[cmdk-group-heading]]:pb-1.5 [&_[cmdk-group-heading]]:text-muted">
      {children}
    </Command.Group>
  );
}

function PaletteItem({ value, onSelect, children }: { readonly value: string; readonly onSelect: () => void; readonly children: ReactNode }) {
  return (
    <Command.Item value={value} onSelect={onSelect} className="flex h-10 cursor-pointer items-center justify-between gap-4 rounded-lg px-3.5 data-[selected=true]:bg-selected">
      {children}
    </Command.Item>
  );
}
