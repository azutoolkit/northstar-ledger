"use client";

import { Plus } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useHistory, useLedger, useOpened } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { requestLabel } from "@/ledger/deposit-requests";
import { depositLeft } from "@/ledger/deposits";
import { type History, rowsOf } from "@/ledger/history";
import { type Customer, invoiceDue, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import { standing } from "@/ledger/repeating";
import { type Action, useActions } from "@/features/command/actions";
import { DepositDetails, depositStatus } from "@/features/deposits/deposit-details";
import { NEW_REQUEST, NewRequest } from "@/features/deposits/new-request";
import { RequestDetails, requestStatus } from "@/features/deposits/request-details";
import { InvoiceDetails } from "@/features/invoices/invoice-details";
import { InvoiceStatusText } from "@/features/invoices/invoice-status";
import { NEW_INVOICE } from "@/features/invoices/use-invoice-draft";
import { NEW_REPEATING, RepeatingDetails } from "@/features/repeating/repeating-details";
import { RepeatingRows } from "@/features/repeating/repeating-rows";
import { DocumentRow } from "@/features/shared/document-row";
import { Facts } from "@/features/shared/facts";
import { mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { BUTTON_LINK } from "@/features/shared/link-style";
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

type ItemName = "invoice" | "repeating" | "deposit" | "request";
type Shown = "invoices" | "repeating" | "deposits" | "depositRequests";

const SHOWN = [
  { value: "invoices", label: "Invoices" },
  { value: "repeating", label: "Repeating" },
  { value: "deposits", label: "Deposits" },
  { value: "depositRequests", label: "Requests" },
] as const satisfies readonly { value: Shown; label: string }[];

const ITEM_OF = { invoices: "invoice", repeating: "repeating", deposits: "deposit", depositRequests: "request" } as const satisfies Record<Shown, ItemName>;
const LIST_OF = { invoice: "invoices", repeating: "repeating", deposit: "deposits", request: "depositRequests" } as const satisfies Record<ItemName, Shown>;

const TITLES = { invoices: "Invoices", repeating: "Repeating invoices", deposits: "Deposits", depositRequests: "Deposit requests" } as const satisfies Record<Shown, string>;

const NOTHING = {
  invoices: "No invoices yet.",
  repeating: "Nothing is billed again and again.",
  deposits: "No deposits yet. Match money that came in under Bank, and keep what is for no invoice.",
  depositRequests: "Nothing was asked for ahead yet.",
} as const satisfies Record<Shown, string>;

const LIST = { href: "/customers", label: "Customers" } as const;

export function CustomerScreen({ id }: { readonly id: string }) {
  const { books, mayChange } = useLedger();
  const item = useOpenItem<ItemName>("invoice", "repeating", "deposit", "request");
  const customer = books && findById(books.customers, id);
  const isBillable = mayChange && customer !== undefined;
  const { open } = item;
  // The same action as everywhere, but here it is known who the invoice is for.
  useActions(useMemo<readonly Action[]>(() => (isBillable ? [{ id: "new-invoice", label: "New invoice", shortcut: "N", group: "Here", run: () => open(NEW_INVOICE) }, { id: "new-repeating", label: "New repeating invoice", group: "Here", run: () => open(NEW_REPEATING, "repeating") }, { id: "new-request", label: "Ask for a deposit", group: "Here", run: () => open(NEW_REQUEST, "request") }] : []), [isBillable, open]));
  const statement = customer && <Link href={`/customers/${encodeURIComponent(customer.id)}/statement`} className={BUTTON_LINK}>Statement</Link>;
  return (
    <Page
      title={customer?.name ?? "Customer"}
      from={LIST}
      aside={
        !isBillable ? statement : (
          <div className="flex flex-wrap justify-end gap-2">
            {statement}
            <Button onClick={() => open(NEW_REQUEST, "request")}>Ask for a deposit</Button>
            <Button onClick={() => open(NEW_REPEATING, "repeating")}>Repeat an invoice</Button>
            <Button shortcut="N" onClick={() => open(NEW_INVOICE)}>
              <Plus aria-hidden className="size-4" />
              New invoice
            </Button>
          </div>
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
  // Following a link to one of the others shows it in its own list.
  if (name && name !== "invoice" && shown !== LIST_OF[name]) setShown(LIST_OF[name]);
  // Those are few, and always here.
  const history = useMemo((): Extract<History, { list: Shown }> | null => (shown === "repeating" ? null : { list: shown, customerId: customer.id }), [shown, customer.id]);
  const past = useHistory(history);
  const invoices = useMemo(() => (history?.list === "invoices" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const deposits = useMemo(() => (history?.list === "deposits" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const requests = useMemo(() => (history?.list === "depositRequests" && past.hasArrived ? rowsOf(books, history, past.end) : []), [books, history, past.hasArrived, past.end]);
  const repeating = useMemo(() => (shown === "repeating" ? standing(books.repeating).filter(({ customerId }) => customerId === customer.id) : []), [books, shown, customer.id]);
  const ids = useMemo(() => [...invoices, ...repeating, ...deposits, ...requests].map(({ id }) => id), [invoices, repeating, deposits, requests]);
  const openRow = useCallback((id: string) => open(id, ITEM_OF[shown]), [open, shown]);
  const { register, remember, restore, actions } = useRowFocus(ids, openId ? openRow : undefined);
  useActions(actions);
  return (
    <Group title={TITLES[shown]} aside={<Segmented label="Show" value={shown} options={SHOWN} onChange={setShown} />}>
      {past.hasArrived && ids.length === 0 && (
        <p className="px-3 text-muted">{NOTHING[shown]}</p>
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
        <RepeatingRows repeating={repeating} openId={openId} register={register} remember={remember} onOpen={openRow} />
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
        {requests.map((one) => (
          <li key={one.id} className="border-b last:border-b-0">
            <DocumentRow
              ref={register(one.id)}
              title={requestLabel(one)}
              detail={one.description}
              amount={one.amount}
              status={<span className="text-muted">{requestStatus(one)}</span>}
              voided={one.withdrawn}
              isOpen={openId === one.id}
              onOpen={() => openRow(one.id)}
              onFocus={() => remember(one.id)}
            />
          </li>
        ))}
      </ul>
      <More past={past} />
      <Drawer open={openId !== null} onClose={close} onClosed={restore}>
        {openId && name === "repeating" && <RepeatingDetails books={books} id={openId} customerId={customer.id} onDone={close} />}
        {openId && name === "deposit" && <OpenDeposit books={books} id={openId} />}
        {openId && name === "request" && (openId === NEW_REQUEST ? <NewRequest customer={customer} onMade={(id) => open(id, "request")} onCancel={close} /> : <OpenRequest books={books} id={openId} />)}
        {openId && name === "invoice" && <InvoiceDetails books={books} id={openId} customerId={customer.id} onDone={close} onOpenFile={(documentId) => router.push(`/invoices?contract=${encodeURIComponent(documentId)}`)} />}
      </Drawer>
    </Group>
  );
}

function OpenDeposit({ books, id }: { readonly books: Books; readonly id: string }) {
  const state = useOpened("deposits", id);
  const deposit = findById(books.deposits, id);
  return deposit ? <DepositDetails key={`${id}-${deposit.revision}`} books={books} deposit={deposit} /> : <Missing state={state} title="This deposit does not exist" />;
}

function OpenRequest({ books, id }: { readonly books: Books; readonly id: string }) {
  const state = useOpened("depositRequests", id);
  const request = findById(books.depositRequests, id);
  return request ? <RequestDetails key={`${id}-${request.revision}`} books={books} request={request} /> : <Missing state={state} title="This deposit request does not exist" />;
}
