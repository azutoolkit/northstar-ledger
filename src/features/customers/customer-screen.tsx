"use client";

import { Plus } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useHistory, useLedger, useOpened } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { depositLeft } from "@/ledger/deposits";
import { type History, rowsOf } from "@/ledger/history";
import { type Customer, invoiceDue, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { type Action, useActions } from "@/features/command/actions";
import { DepositDetails, depositStatus } from "@/features/deposits/deposit-details";
import { InvoiceDetails } from "@/features/invoices/invoice-details";
import { InvoiceStatusText } from "@/features/invoices/invoice-status";
import { NEW_INVOICE } from "@/features/invoices/use-invoice-draft";
import { DocumentRow } from "@/features/shared/document-row";
import { Facts } from "@/features/shared/facts";
import { mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { Missing } from "@/features/shared/missing";
import { More } from "@/features/shared/more";
import { owedByCustomers, owingOf } from "@/features/shared/owing";
import { Page } from "@/features/shared/page";
import { Standing } from "@/features/shared/standing";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { Button } from "@/ui/button";
import { Segmented } from "@/ui/field";
import { Drawer } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { CustomerTerms } from "./customer-terms";

type ItemName = "invoice" | "deposit";
type Shown = "invoices" | "deposits";

const SHOWN = [
  { value: "invoices", label: "Invoices" },
  { value: "deposits", label: "Deposits" },
] as const satisfies readonly { value: Shown; label: string }[];

const LIST = { href: "/customers", label: "Customers" } as const;

export function CustomerScreen({ id }: { readonly id: string }) {
  const { books, mayChange } = useLedger();
  const item = useOpenItem<ItemName>("invoice", "deposit");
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
  readonly item: ReturnType<typeof useOpenItem<ItemName>>;
}

function Details({ books, customer, item }: DetailsProps) {
  const { mayChange } = useLedger();
  const [isChanging, setChanging] = useState(false);
  return (
    <div className="space-y-12">
      <Standing owing={owingOf(owedByCustomers(books, today()), customer.id)} other={(credit) => <>You hold {credit} of theirs in deposits</>}>Owed to you</Standing>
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
      <Documents books={books} customer={customer} item={item} />
    </div>
  );
}

function Documents({ books, customer, item: { name, id: openId, open, close } }: DetailsProps) {
  const router = useRouter();
  const [shown, setShown] = useState<Shown>("invoices");
  // Following a link to a deposit shows it in its own list.
  if (name === "deposit" && shown !== "deposits") setShown("deposits");
  const history = useMemo((): Extract<History, { list: Shown }> => ({ list: shown, customerId: customer.id }), [shown, customer.id]);
  const past = useHistory(history);
  const invoices = useMemo(() => (history.list === "invoices" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const deposits = useMemo(() => (history.list === "deposits" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const ids = useMemo(() => [...invoices, ...deposits].map(({ id }) => id), [invoices, deposits]);
  const openRow = useCallback((id: string) => open(id, shown === "invoices" ? "invoice" : "deposit"), [open, shown]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? openRow : undefined);
  useActions(actions);
  const depositId = name === "deposit" ? openId : null;
  const state = useOpened("deposits", depositId);
  const deposit = depositId ? findById(books.deposits, depositId) : undefined;
  return (
    <Group title={shown === "invoices" ? "Invoices" : "Deposits"} aside={<Segmented label="Show" value={shown} options={SHOWN} onChange={setShown} />}>
      {past.hasArrived && ids.length === 0 && (
        <p className="px-3 text-muted">{shown === "invoices" ? "No invoices yet." : "No deposits yet. Match money that came in under Bank, and keep what is for no invoice."}</p>
      )}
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
              onOpen={() => openRow(invoice.id)}
              onFocus={() => remember(invoice.id)}
            />
          </li>
        ))}
        {deposits.map((one) => (
          <li key={one.id} className="border-b last:border-b-0">
            <DocumentRow
              ref={register(one.id)}
              title="Deposit"
              detail={mediumDate(one.on)}
              amount={depositLeft(one) > 0 ? depositLeft(one) : one.amount}
              status={<span className="text-muted">{depositStatus(one)}</span>}
              voided={one.voided}
              isOpen={openId === one.id}
              onOpen={() => openRow(one.id)}
              onFocus={() => remember(one.id)}
            />
          </li>
        ))}
      </ul>
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {deposit && <DepositDetails key={`${deposit.id}-${deposit.revision}`} books={books} deposit={deposit} />}
        {depositId && !deposit && <Missing state={state} title="This deposit does not exist" />}
        {openId && !depositId && <InvoiceDetails books={books} id={openId} customerId={customer.id} onDone={close} onOpenFile={(documentId) => router.push(`/invoices?contract=${encodeURIComponent(documentId)}`)} />}
      </Drawer>
    </Group>
  );
}
