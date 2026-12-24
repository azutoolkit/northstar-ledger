"use client";

import { Command } from "cmdk";
import { useRouter } from "next/navigation";
import { type ReactNode, useMemo, useRef, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName, vendorName } from "@/ledger/books";
import { invoiceTotal } from "@/ledger/invoices";
import { type SourceType, totalDebit } from "@/ledger/journal";
import { formatMoney } from "@/ledger/money";
import { invoiceLabel, isDiscarded } from "@/features/invoices/describe";
import { shortDate } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Kbd } from "@/ui/kbd";
import { Modal } from "@/ui/sheet";
import { type Action, useActionRegistry } from "./actions";

const MOVES = new Set(["row-next", "row-previous"]);
const GROUP_ORDER = ["Here", "Go to", "Settings"] as const satisfies readonly Action["group"][];
const MAX_RESULTS = 6;
/** Entries whose document is found by the same words. */
const FOUND_ELSEWHERE: ReadonlySet<SourceType> = new Set(["BILL", "INVOICE", "SETTLEMENT", "BANK"]);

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

function search(books: Books, text: string): readonly Hit[] {
  const wanted = text.trim().toLowerCase();
  if (wanted.length < 2) return [];
  const has = (...fields: string[]) => fields.some((field) => field.toLowerCase().includes(wanted));
  const proposals = books.proposals
    .filter((proposal) => proposal.status === "PENDING" && has(vendorName(books, proposal.vendorId), proposal.billNumber))
    .map((proposal): Hit => ({
      id: proposal.id, title: `${vendorName(books, proposal.vendorId)}, ${proposal.billNumber}, in the queue`,
      detail: <Money amount={proposal.amount} />, href: `/?proposal=${proposal.id}`,
    }));
  const bills = books.bills
    .filter((bill) => has(vendorName(books, bill.vendorId), bill.number))
    .toReversed()
    .map((bill): Hit => ({
      id: bill.id, title: `${vendorName(books, bill.vendorId)}, bill ${bill.number}`,
      detail: <Money amount={bill.amount} />, href: `/bills?bill=${bill.id}`,
    }));
  const invoices = books.invoices
    .filter((invoice) => !isDiscarded(invoice) && has(customerName(books, invoice.customerId), invoiceLabel(invoice)))
    .toReversed()
    .map((invoice): Hit => ({
      id: invoice.id, title: `${customerName(books, invoice.customerId)}, ${invoiceLabel(invoice).toLowerCase()}`,
      detail: <Money amount={invoiceTotal(invoice)} />, href: `/invoices?invoice=${invoice.id}`,
    }));
  const bankLines = books.bankLines
    .filter((line) => has(line.description, formatMoney(line.amount)))
    .toReversed()
    .map((line): Hit => ({ id: line.id, title: `Bank, ${line.description}, ${shortDate(line.on)}`, detail: <Money amount={line.amount} />, href: `/bank?line=${line.id}` }));
  const entries = books.journal
    .filter((entry) => !FOUND_ELSEWHERE.has(entry.source.type) && has(entry.description, String(entry.number)))
    .toReversed()
    .map((entry): Hit => ({
      id: entry.id, title: `Entry ${entry.number}, ${entry.description}`,
      detail: <Money amount={totalDebit(entry.lines)} />, href: `/ledger?entry=${entry.id}`,
    }));
  return [proposals, bills, invoices, bankLines, entries].flatMap((hits) => hits.slice(0, MAX_RESULTS));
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
  const hits = useMemo(() => (books ? search(books, text) : []), [books, text]);
  const groups = GROUP_ORDER.map((group) => [group, matching.filter((action) => action.group === group)] as const).filter(([, items]) => items.length > 0);

  return (
    <Command label="Command palette" shouldFilter={false} loop className="flex max-h-[inherit] flex-col">
      <Command.Input
        data-autofocus
        value={text}
        onValueChange={setText}
        placeholder="Search or type a command"
        className="h-13 w-full shrink-0 border-b bg-transparent px-5 text-base outline-none placeholder:text-muted"
      />
      <Command.List className="overflow-y-auto overscroll-contain p-1.5">
        <Command.Empty className="px-4 py-10 text-center text-muted">Nothing matches “{text}”</Command.Empty>
        {hits.length > 0 && (
          <PaletteGroup heading="Found">
            {hits.map((hit) => (
              <PaletteItem key={hit.id} value={hit.id} onSelect={() => onChoose(() => router.push(hit.href))}>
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
