"use client";

import Link from "next/link";
import { type ReactNode, useState } from "react";
import { useLedger, useOpened } from "@/data/use-ledger";
import { type Books, findById, personName } from "@/ledger/books";
import { reversible as findReversible } from "@/ledger/commands";
import { invoiceNumber } from "@/ledger/invoices";
import { type JournalEntry, type SourceType, findReversal, totalDebit } from "@/ledger/journal";
import { movementLabel } from "@/ledger/payouts";
import { Facts, Section } from "@/features/shared/facts";
import { dateTime, longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Drawer, DrawerLayout } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";

export const SOURCE_LABELS: Readonly<Record<SourceType, string>> = {
  OPENING: "Opening balance",
  INVOICE: "Invoice",
  CUSTOMER_PAYMENT: "Customer payment",
  SETTLEMENT: "Bank match",
  CREDIT_NOTE: "Credit note",
  WRITE_OFF: "Write-off",
  CARD_SALES: "Card sales",
  BANK: "Bank line",
  BILL: "Vendor bill",
  MOVEMENT: "Payment service",
  BILL_PAYMENT: "Bill payment",
  VENDOR_CREDIT: "Vendor credit",
  DEPOSIT: "Deposit used",
  SWEEP: "Transfer with Plaid",
  REVERSAL: "Reversal",
};

interface EntryDrawerProps {
  readonly books: Books;
  readonly id: string | null;
  readonly onOpen: (id: string) => void;
  readonly onClose: () => void;
  readonly onClosed: () => void;
}

export function EntryDrawer({ books, id, onOpen, onClose, onClosed }: EntryDrawerProps) {
  const state = useOpened("journal", id);
  const entry = id ? findById(books.journal, id) : undefined;
  return (
    <Drawer open={id !== null} onClose={onClose} onClosed={onClosed}>
      {entry ? (
        <Entry key={entry.id} books={books} entry={entry} onOpen={onOpen} />
      ) : (
        <Missing state={state} title="This entry does not exist" />
      )}
    </Drawer>
  );
}

function Entry({ books, entry, onOpen }: { readonly books: Books; readonly entry: JournalEntry; readonly onOpen: (id: string) => void }) {
  const original = entry.reversesId ? findById(books.journal, entry.reversesId) : undefined;
  const reversal = findReversal(books.journal, entry.id);
  const bill = findById(books.bills, entry.source.id);
  const credit = findById(books.vendorCredits, entry.source.id);
  const invoice = findById(books.invoices, entry.source.id);
  const line = findById(books.bankLines, entry.source.id);
  const movement = findById(books.movements, entry.source.id);
  const entryLink = (target: JournalEntry): ReactNode => (
    <button type="button" className={`figures ${linkStyle}`} onClick={() => onOpen(target.id)}>
      {target.number}
    </button>
  );
  const facts: (readonly [string, ReactNode])[] = [
    ["Source", SOURCE_LABELS[entry.source.type]],
    ["Posted to", longDate(entry.postingDate)],
    ["Posted by", personName(books, entry.actorId)],
    ["Recorded", dateTime(entry.postedAt)],
  ];
  if (bill) facts.push(["Bill", <Link key="bill" href={`/bills?bill=${bill.id}`} className={linkStyle}>{bill.number}</Link>]);
  if (credit) facts.push(["Credit", <Link key="credit" href={`/bills?credit=${credit.id}`} className={linkStyle}>{credit.number}</Link>]);
  if (invoice) facts.push(["Invoice", <Link key="invoice" href={`/invoices?invoice=${invoice.id}`} className={linkStyle}>{invoiceNumber(invoice)}</Link>]);
  if (line) facts.push(["Bank line", <Link key="line" href={`/bank?line=${line.id}`} className={linkStyle}>{line.description}</Link>]);
  if (movement && !movement.bankLineId) facts.push(["About", <Link key="movement" href={`/bank?movement=${movement.id}`} className={linkStyle}>{movementLabel(books, movement)}</Link>]);
  if (original) facts.push(["Reverses", entryLink(original)]);
  if (reversal) facts.push(["Reversed by", entryLink(reversal)]);

  return (
    <DrawerLayout title={entry.description} subtitle={<>Entry <span className="figures">{entry.number}</span></>} footer={<Reverse books={books} entry={entry} onReversed={onOpen} />}>
      <div className="mt-2 mb-6">
        <Money amount={totalDebit(entry.lines)} className="text-figure font-medium" />
      </div>
      <JournalPreview caption={`Lines of entry ${entry.number}`} lines={entry.lines} />
      <Section title="Record">
        <Facts items={facts} />
      </Section>
    </DrawerLayout>
  );
}

interface ReverseProps {
  readonly books: Books;
  readonly entry: JournalEntry;
  readonly onReversed: (id: string) => void;
}

function Reverse({ books, entry, onReversed }: ReverseProps) {
  const { run, mayChange } = useLedger();
  const { show } = useToasts();
  const [asking, setAsking] = useState(false);
  const reversible = findReversible(books, entry);
  if (!reversible.ok) return <p className="text-muted">{reversible.error.message}</p>;

  const reverse = () => {
    const result = run({ type: "reverse", entryId: entry.id });
    if (!result.ok) return show({ text: result.error.message, tone: "problem" });
    if (result.value.kind !== "reversed") return;
    show({ text: `Entry ${result.value.reversal.number} reverses entry ${entry.number}` });
    onReversed(result.value.reversal.id);
  };

  return asking ? (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-40 flex-1 text-pretty text-muted">This posts an opposite entry today and voids the {"bill" in reversible.value ? "bill" : "credit"}.</p>
      <div className="flex gap-2">
        <Button variant="ghost" onClick={() => setAsking(false)}>
          Keep it
        </Button>
        <Button variant="danger" autoFocus onClick={reverse}>
          Reverse entry
        </Button>
      </div>
    </div>
  ) : (
    <div className="flex items-center justify-between gap-4">
      <p className="text-muted">Posted entries cannot be changed.</p>
      {mayChange && <Button onClick={() => setAsking(true)}>Reverse</Button>}
    </div>
  );
}
