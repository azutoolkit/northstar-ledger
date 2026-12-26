"use client";

import { Plus } from "lucide-react";
import { useCallback, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { type HistoryState, useHistory, useLedger } from "@/data/use-ledger";
import { type Books, customerName } from "@/ledger/books";
import { type Invoice, invoiceDue, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { type History, rowsOf } from "@/ledger/history";
import { sumBy } from "@/ledger/money";
import { newestFirst, placeOfInvoice } from "@/ledger/order";
import { standing } from "@/ledger/repeating";
import { useActions } from "@/features/command/actions";
import { NEW_REPEATING, RepeatingDetails } from "@/features/repeating/repeating-details";
import { RepeatingRows } from "@/features/repeating/repeating-rows";
import { DropFiles } from "@/features/shared/drop-files";
import { DocumentRow } from "@/features/shared/document-row";
import { Money } from "@/features/shared/money";
import { More } from "@/features/shared/more";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Button } from "@/ui/button";
import { Segmented } from "@/ui/field";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { ContractDetails } from "./contract-details";
import { IncomingContracts, UploadContract } from "./incoming-contracts";
import { InvoiceDetails } from "./invoice-details";
import { InvoiceStatusText } from "./invoice-status";
import { type IncomingContractsState, useIncomingContracts } from "./use-incoming-contracts";
import { NEW_INVOICE } from "./use-invoice-draft";

type Filter = "unpaid" | "drafts" | "all" | "repeating";

const FILTERS = [
  { value: "unpaid", label: "Unpaid" },
  { value: "drafts", label: "Drafts" },
  { value: "all", label: "All" },
  { value: "repeating", label: "Repeating" },
] as const satisfies readonly { value: Filter; label: string }[];

const EMPTY: Readonly<Record<Filter, readonly [title: string, text: string]>> = {
  unpaid: ["Nothing is owed", "Every finalized invoice has been paid."],
  drafts: ["No drafts", "A draft waits here until you finalize it."],
  all: ["No invoices yet", "Create one to bill a customer."],
  repeating: ["Nothing repeats yet", "What a customer is billed again and again is written by itself."],
};

/** Only this list goes back further than the work that is open. */
const ALL: History = { list: "invoices" };

function rowsFor(books: Books, filter: Filter, past: HistoryState): readonly Invoice[] {
  switch (filter) {
    case "unpaid":
      return books.invoices.filter((invoice) => invoiceDue(invoice) > 0).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
    case "drafts":
      return newestFirst(books.invoices.filter((invoice) => invoice.state === "DRAFT"), placeOfInvoice);
    case "all":
      return past.hasArrived ? rowsOf(books, { list: "invoices" }, past.end) : [];
    case "repeating":
      return [];
  }
}

export function InvoicesScreen() {
  const [filter, setFilter] = useState<Filter>("unpaid");
  const { mayChange } = useLedger();
  const { name, id, open, close } = useOpenItem<OpenKind>("invoice", "contract", "repeating");
  const incoming = useIncomingContracts(useCallback((documentId: string) => open(documentId, "contract"), [open]));
  return (
    <Page
      title="Invoices"
      aside={
        <div className="flex flex-wrap items-center gap-2">
          <Segmented label="Show invoices" value={filter} options={FILTERS} onChange={setFilter} />
          {mayChange && (
            <Button shortcut="N" onClick={() => (filter === "repeating" ? open(NEW_REPEATING, "repeating") : open(NEW_INVOICE))}>
              <Plus aria-hidden className="size-4" />
              {filter === "repeating" ? "New repeating invoice" : "New invoice"}
            </Button>
          )}
          {incoming.add && <UploadContract onAdd={incoming.add} />}
        </div>
      }
    >
      {(books) => (
        <>
          {incoming.add && <DropFiles onDrop={incoming.add}>Drop contracts or invoices to make drafts of them</DropFiles>}
          <Invoices books={books} filter={filter} incoming={incoming} openKind={name} openId={id} onOpen={open} onClose={close} />
        </>
      )}
    </Page>
  );
}

/** What the drawer can show. */
type OpenKind = "invoice" | "contract" | "repeating";

interface InvoicesProps {
  readonly books: Books;
  readonly filter: Filter;
  readonly incoming: IncomingContractsState;
  readonly openKind: OpenKind | undefined;
  readonly openId: string | null;
  readonly onOpen: (id: string, as?: OpenKind) => void;
  readonly onClose: () => void;
}

function Invoices({ books, filter, incoming, openKind, openId, onOpen, onClose }: InvoicesProps) {
  const past = useHistory(filter === "all" ? ALL : null);
  const invoices = useMemo(() => rowsFor(books, filter, past), [books, filter, past]);
  const repeating = useMemo(() => (filter === "repeating" ? standing(books.repeating) : []), [books, filter]);
  const ready = incoming.ready;
  const ids = useMemo(() => [...ready, ...invoices, ...repeating].map(({ id }) => id), [ready, invoices, repeating]);
  const openRow = useCallback((id: string) => onOpen(id, ready.some((file) => file.id === id) ? "contract" : repeating.some((one) => one.id === id) ? "repeating" : "invoice"), [onOpen, ready, repeating]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? openRow : undefined);
  useActions(actions);
  const overdue = invoices.filter((invoice) => invoiceDue(invoice) > 0 && invoice.dueDate < today());
  const [emptyTitle, emptyText] = EMPTY[filter];

  return (
    <>
      <IncomingContracts incoming={incoming} openId={openId} register={register} onFocus={remember} onOpen={openRow} />
      {filter === "unpaid" && invoices.length > 0 && (
        <div className="mb-8 px-3">
          <Money amount={sumBy(invoices, invoiceDue)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">
            Owed by customers
            {overdue.length > 0 && <span className="text-stop">, <Money amount={sumBy(overdue, invoiceDue)} /> of it late</span>}
          </p>
        </div>
      )}
      {!past.hasArrived ? null : invoices.length + repeating.length === 0 ? (
        <EmptyState title={emptyTitle}>{emptyText}</EmptyState>
      ) : (
        <ul>
          {invoices.map((invoice) => (
            <li key={invoice.id} className="border-b last:border-b-0">
              <DocumentRow
                ref={register(invoice.id)}
                title={customerName(books, invoice.customerId)}
                detail={invoiceLabel(invoice)}
                amount={invoiceDue(invoice) > 0 ? invoiceDue(invoice) : invoiceTotal(invoice)}
                status={<InvoiceStatusText invoice={invoice} />}
                voided={invoice.state === "VOID"}
                isOpen={openId === invoice.id}
                onOpen={() => onOpen(invoice.id)}
                onFocus={() => remember(invoice.id)}
              />
            </li>
          ))}
          <RepeatingRows books={books} repeating={repeating} openId={openId} register={register} remember={remember} onOpen={openRow} />
        </ul>
      )}
      <More past={past} />
      <Drawer open={openId !== null} onClose={onClose} onClosed={restore}>
        {openId && openKind === "contract" && <ContractDetails key={openId} books={books} id={openId} onOpenInvoice={onOpen} onDone={onClose} />}
        {openId && openKind === "repeating" && <RepeatingDetails books={books} id={openId} onDone={onClose} />}
        {openId && openKind === "invoice" && <InvoiceDetails books={books} id={openId} onDone={onClose} onOpenFile={(documentId) => onOpen(documentId, "contract")} />}
      </Drawer>
    </>
  );
}
