"use client";

import { Download, FileText, Printer } from "lucide-react";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { today } from "@/data/clock";
import { useCustomerStatement } from "@/data/use-customer-statement";
import { useStatementDelivery } from "@/data/use-delivery";
import { useLedger } from "@/data/use-ledger";
import { type Books, findById } from "@/ledger/books";
import { type CustomerStatement, lateness, spanProblem, statementCsv, statementFile } from "@/ledger/customer-statement";
import type { Customer } from "@/ledger/invoices";
import { type Span, readSpan, spanAround, spanKey } from "@/ledger/spans";
import { MailList } from "@/features/invoices/mail-list";
import { SendForm } from "@/features/invoices/send-form";
import { longDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { Money } from "@/features/shared/money";
import { Page } from "@/features/shared/page";
import { SpanPicker } from "@/features/shared/span-picker";
import { Button, IconButton } from "@/ui/button";
import { saveFile } from "@/ui/save-file";
import { Drawer, DrawerLayout } from "@/ui/sheet";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { useToasts } from "@/ui/toast";
import { AccountLines } from "./account-lines";

/** A customer's account in some days. Which days is in the address, so a link or a bookmark opens the same. */
export function StatementScreen({ id }: { readonly id: string }) {
  const { books } = useLedger();
  const customer = books && findById(books.customers, id);
  const span = readSpan(useSearchParams().get("period") ?? "") ?? spanAround("month", today());
  return (
    <Page title="Statement" from={{ href: `/customers/${encodeURIComponent(id)}`, label: customer?.name ?? "Customer" }}>
      {(loaded) => (customer ? <Statement key={spanKey(span)} books={loaded} customer={customer} span={span} /> : <EmptyState title="This customer does not exist">The link may come from another company.</EmptyState>)}
    </Page>
  );
}

interface StatementProps {
  readonly books: Books;
  readonly customer: Customer;
  readonly span: Span;
}

function Statement({ books, customer, span }: StatementProps) {
  const problem = spanProblem(span.from, span.to, today());
  const { statement, isFailed, reload } = useCustomerStatement({ customerId: customer.id, from: span.from, to: span.to }, problem === undefined);
  return (
    <>
      <SpanPicker page={`/customers/${encodeURIComponent(customer.id)}/statement`} span={span} />
      {problem ? (
        <EmptyState title="No statement of these days">{problem}</EmptyState>
      ) : statement ? (
        <Account books={books} customer={customer} statement={statement} />
      ) : isFailed ? (
        <EmptyState title="The statement could not be loaded" action={<Button onClick={reload}>Try again</Button>}>Check your connection, then try again.</EmptyState>
      ) : (
        <SkeletonRows label="Loading the statement" />
      )}
    </>
  );
}

function Account({ books, customer, statement }: Omit<StatementProps, "span"> & { readonly statement: CustomerStatement }) {
  const { mayChange } = useLedger();
  const { show } = useToasts();
  const sent = useStatementDelivery(statement);
  const [isSending, setSending] = useState(false);
  const { from, to, after, deposits, lines, before } = statement;
  const file = statementFile(statement);
  const isEmpty = lines.length === 0 && before === 0 && deposits === 0;
  const downloadCsv = () => saveFile(new Blob(["\uFEFF", statementCsv(statement, customer.name)], { type: "text/csv;charset=utf-8" }), `${file}.csv`);
  const downloadPdf = async () => {
    try {
      if (sent) saveFile(await sent.pdf(), `${file}.pdf`);
    } catch {
      show({ text: "The PDF could not be made. Try again.", tone: "problem" });
    }
  };
  return (
    <>
      <div className="mt-8 flex flex-wrap items-end justify-between gap-x-6 gap-y-3 px-3">
        <div>
          <p className="hidden text-base font-semibold print:block">{books.company}</p>
          <h2 className="text-base font-medium">{customer.name}</h2>
          <p className="text-muted">{longDate(from)} to {longDate(to)}, in US dollars.</p>
        </div>
        <div className="flex items-center gap-1 print:hidden">
          <IconButton label="Download as a spreadsheet" onClick={downloadCsv}><Download className="size-4" /></IconButton>
          {sent ? (
            <IconButton label="Download PDF" onClick={() => void downloadPdf()}><FileText className="size-4" /></IconButton>
          ) : (
            <IconButton label="Print or save as PDF" onClick={() => window.print()}><Printer className="size-4" /></IconButton>
          )}
          {mayChange && <Button className="ml-2" disabled={isEmpty} onClick={() => setSending(true)}>Send</Button>}
        </div>
      </div>
      <AccountLines statement={statement} />
      <dl className="mt-6 ml-auto grid max-w-xs grid-cols-[1fr_auto] gap-y-2 px-3">
        {lateness(statement).map(({ name, amount }) => (
          <div key={name} className="contents"><dt className="text-muted">{name}</dt><dd className="text-right"><Money amount={amount} /></dd></div>
        ))}
      </dl>
      {deposits !== 0 && <p className="mt-6 px-3 text-pretty text-muted">They paid <Money amount={deposits} className="text-ink" /> ahead that is not used yet. It is not taken off what is owed.</p>}
      {sent?.delivery && sent.delivery.mails.length > 0 && (
        <div className="mt-12 print:hidden"><Group title="Statements sent"><div className="px-3"><MailList books={books} mails={sent.delivery.mails} /></div></Group></div>
      )}
      <Drawer open={isSending} onClose={() => setSending(false)}>
        {isSending && (
          <DrawerLayout
            title={`Send to ${customer.name}`}
            subtitle="A mail with this statement as a PDF"
            footer={
              sent?.delivery?.canMail ? (
                <SendForm
                  email={customer.email} label="The statement" example={`Hello ${customer.name}, here is your statement.`} what="statement" onDone={() => setSending(false)}
                  onSend={(typed) => (client, by) => client.sendStatement({ ...by, customerId: customer.id, from, to, ...typed })}
                />
              ) : (
                <div className="flex items-center justify-between gap-3">
                  <p className="text-pretty text-muted">{sent ? "A sample company sends no mail. You can download the PDF." : "Sending needs the server."}</p>
                  <Button onClick={() => setSending(false)}>Back</Button>
                </div>
              )
            }
          >
            <p className="mt-2 mb-1 text-muted">Owed on {longDate(to)}</p>
            <Money amount={after} className="text-figure font-medium" />
            <p className="mt-5 text-pretty text-muted">It shows what was owed before {longDate(from)}, each invoice, payment and credit since, and how late the rest is. How to pay is under it, as on your invoices.</p>
          </DrawerLayout>
        )}
      </Drawer>
    </>
  );
}
