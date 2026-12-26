"use client";

import { useSession } from "@/data/session";
import { type SentDocument, useDelivery } from "@/data/use-delivery";
import { type Books, customerName, findById } from "@/ledger/books";
import { type Paper, paperTitle } from "@/ledger/paper";
import { Button } from "@/ui/button";
import { DrawerLayout } from "@/ui/sheet";
import { InvoicePaper } from "./paper";
import { SendForm } from "./send-form";

interface SendDocumentProps {
  readonly books: Books;
  readonly document: SentDocument;
  readonly customerId: string;
  readonly paperFor: (company: string) => Paper;
  readonly onDone: () => void;
}

/** An invoice or a deposit request as its customer will see it, and who it goes to. */
export function SendDocument({ books, document, customerId, paperFor, onDone }: SendDocumentProps) {
  const { company } = useSession();
  const sent = useDelivery(document);
  const customer = findById(books.customers, customerId);
  const paper = paperFor(company);
  const label = paperTitle(paper);
  const form = (
    <SendForm
      email={customer?.email} label={label} example={`Hello ${paper.customer}, here is ${label.toLowerCase()}.`} what={paper.request ? "request" : "invoice"} onDone={onDone}
      onSend={(typed) => (client, by) => client.sendDocument({ ...by, document, ...typed })}
    />
  );
  const canMail = sent?.delivery?.canMail;

  const notHere = (
    <div className="flex items-center justify-between gap-3">
      <p className="text-pretty text-muted">{canMail === false ? "A sample company sends no mail. You can copy the link and download the PDF." : "Sending needs the server. This is what a customer would get."}</p>
      <Button onClick={onDone}>Back</Button>
    </div>
  );

  return (
    <DrawerLayout title={`Send to ${customerName(books, customerId)}`} subtitle="A mail with a link to this, and the PDF" footer={!sent || canMail === false ? notHere : form}>
      <InvoicePaper paper={paper} logo={books.letterhead.logo} />
    </DrawerLayout>
  );
}
