"use client";

import { Plus } from "lucide-react";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { type HistoryState, useHistory, useLedger } from "@/data/use-ledger";
import { type Books, customerName } from "@/ledger/books";
import { type Invoice, invoiceDue, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { type History, rowsOf } from "@/ledger/history";
import { sumBy } from "@/ledger/money";
import { newestFirst, placeOfInvoice } from "@/ledger/order";
import { useActions } from "@/features/command/actions";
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
import { InvoiceDetails } from "./invoice-details";
import { InvoiceStatusText } from "./invoice-status";
import { NEW_INVOICE } from "./use-invoice-draft";

type Filter = "unpaid" | "drafts" | "all";

const FILTERS = [
  { value: "unpaid", label: "Unpaid" },
  { value: "drafts", label: "Drafts" },
  { value: "all", label: "All" },
] as const satisfies readonly { value: Filter; label: string }[];

const EMPTY: Readonly<Record<Filter, readonly [title: string, text: string]>> = {
  unpaid: ["Nothing is owed", "Every finalized invoice has been paid."],
  drafts: ["No drafts", "A draft waits here until you finalize it."],
  all: ["No invoices yet", "Create one to bill a customer."],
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
  }
}

export function InvoicesScreen() {
  const [filter, setFilter] = useState<Filter>("unpaid");
  const { mayChange } = useLedger();
  const { id, open, close } = useOpenItem("invoice");
  return (
    <Page
      title="Invoices"
      aside={
        <div className="flex flex-wrap items-center gap-2">
          <Segmented label="Show invoices" value={filter} options={FILTERS} onChange={setFilter} />
          {mayChange && (
            <Button shortcut="N" onClick={() => open(NEW_INVOICE)}>
              <Plus aria-hidden className="size-4" />
              New invoice
            </Button>
          )}
        </div>
      }
    >
      {(books) => <Invoices books={books} filter={filter} openId={id} onOpen={open} onClose={close} />}
    </Page>
  );
}

interface InvoicesProps {
  readonly books: Books;
  readonly filter: Filter;
  readonly openId: string | null;
  readonly onOpen: (id: string) => void;
  readonly onClose: () => void;
}

function Invoices({ books, filter, openId, onOpen, onClose }: InvoicesProps) {
  const past = useHistory(filter === "all" ? ALL : null);
  const invoices = useMemo(() => rowsFor(books, filter, past), [books, filter, past]);
  const ids = useMemo(() => invoices.map((invoice) => invoice.id), [invoices]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? onOpen : undefined);
  useActions(actions);
  const overdue = invoices.filter((invoice) => invoiceDue(invoice) > 0 && invoice.dueDate < today());
  const [emptyTitle, emptyText] = EMPTY[filter];

  return (
    <>
      {filter === "unpaid" && invoices.length > 0 && (
        <div className="mb-8 px-3">
          <Money amount={sumBy(invoices, invoiceDue)} className="text-figure font-medium" />
          <p className="mt-1 text-muted">
            Owed by customers
            {overdue.length > 0 && <span className="text-stop">, <Money amount={sumBy(overdue, invoiceDue)} /> of it late</span>}
          </p>
        </div>
      )}
      {!past.hasArrived ? null : invoices.length === 0 ? (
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
        </ul>
      )}
      <More past={past} />
      <Drawer open={openId !== null} onClose={onClose} onClosed={restore}>
        {openId && <InvoiceDetails books={books} id={openId} onDone={onClose} />}
      </Drawer>
    </>
  );
}
