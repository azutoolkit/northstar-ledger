"use client";

import { Plus } from "lucide-react";
import { useRouter } from "next/navigation";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useHistory, useLedger } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { type History, rowsOf } from "@/ledger/history";
import { type Customer, invoiceDue, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { type Action, useActions } from "@/features/command/actions";
import { InvoiceDetails } from "@/features/invoices/invoice-details";
import { InvoiceStatusText } from "@/features/invoices/invoice-status";
import { NEW_INVOICE } from "@/features/invoices/use-invoice-draft";
import { DocumentRow } from "@/features/shared/document-row";
import { Facts } from "@/features/shared/facts";
import { mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { More } from "@/features/shared/more";
import { owedByCustomers, owingOf } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { Standing } from "@/features/shared/standing";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Button } from "@/ui/button";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { CustomerTerms } from "./customer-terms";

const LIST = { href: "/customers", label: "Customers" } as const;

export function CustomerScreen({ id }: { readonly id: string }) {
  const { books, mayChange } = useLedger();
  const item = useOpenItem("invoice");
  const customer = books && findById(books.customers, id);
  const isBillable = mayChange && customer !== undefined;
  const { open } = item;
  // The same action as everywhere, but here it is known who the invoice is for.
  useActions(useMemo<readonly Action[]>(() => (isBillable ? [{ id: "new-invoice", label: "New invoice", shortcut: "N", group: "Here", run: () => open(NEW_INVOICE) }] : []), [isBillable, open]));
  return (
    <Page
      title={customer?.name ?? "Customer"}
      from={LIST}
      aside={
        isBillable && (
          <Button shortcut="N" onClick={() => open(NEW_INVOICE)}>
            <Plus aria-hidden className="size-4" />
            New invoice
          </Button>
        )
      }
    >
      {(loaded) =>
        customer ? <Details books={loaded} customer={customer} item={item} /> : <EmptyState title="This customer does not exist">The link may come from another company.</EmptyState>
      }
    </Page>
  );
}

interface DetailsProps {
  readonly books: Books;
  readonly customer: Customer;
  readonly item: ReturnType<typeof useOpenItem<"invoice">>;
}

function Details({ books, customer, item }: DetailsProps) {
  const { mayChange } = useLedger();
  const [isChanging, setChanging] = useState(false);
  return (
    <div className="space-y-12">
      <Standing owing={owingOf(owedByCustomers(books, today()), customer.id)}>Owed to you</Standing>
      <Group title="Details" aside={mayChange && !isChanging && <Button onClick={() => setChanging(true)}>Change</Button>}>
        {isChanging ? (
          <CustomerTerms customer={customer} onDone={() => setChanging(false)} />
        ) : (
          <div className="px-3">
            <Facts
              items={[
                ["Email", customer.email ? <span className="wrap-anywhere">{customer.email}</span> : <span className="text-muted">None, so nothing can be sent</span>],
                ["Address", customer.address ? <span className="whitespace-pre-line wrap-anywhere">{customer.address}</span> : <span className="text-muted">None</span>],
                ["Days to pay", customer.termsDays === 0 ? "Due at once" : String(customer.termsDays)],
              ]}
            />
          </div>
        )}
      </Group>
      <Invoices books={books} customer={customer} item={item} />
    </div>
  );
}

function Invoices({ books, customer, item: { id: openId, open, close } }: DetailsProps) {
  const router = useRouter();
  const history = useMemo(() => ({ list: "invoices", customerId: customer.id }) as const satisfies History, [customer.id]);
  const past = useHistory(history);
  const invoices = useMemo(() => (past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const ids = useMemo(() => invoices.map(({ id }) => id), [invoices]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? open : undefined);
  useActions(actions);
  return (
    <Group title="Invoices">
      {past.hasArrived && invoices.length === 0 && <p className="px-3 text-muted">No invoices yet.</p>}
      <ul>
        {invoices.map((invoice) => (
          <li key={invoice.id} className="border-b last:border-b-0">
            <DocumentRow
              ref={register(invoice.id)}
              title={invoiceLabel(invoice)}
              detail={mediumDate(invoice.issueDate)}
              amount={invoiceDue(invoice) > 0 ? invoiceDue(invoice) : invoiceTotal(invoice)}
              status={<InvoiceStatusText invoice={invoice} />}
              voided={invoice.state === "VOID"}
              isOpen={openId === invoice.id}
              onOpen={() => open(invoice.id)}
              onFocus={() => remember(invoice.id)}
            />
          </li>
        ))}
      </ul>
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {openId && <InvoiceDetails books={books} id={openId} customerId={customer.id} onDone={close} onOpenFile={(documentId) => router.push(`/invoices?contract=${encodeURIComponent(documentId)}`)} />}
      </Drawer>
    </Group>
  );
}
