"use client";

import { type FormEvent, useState } from "react";
import { useSession } from "@/data/session";
import { type SentDocument, useDelivery } from "@/data/use-delivery";
import { useWork } from "@/data/use-work";
import { type Books, customerName, findById } from "@/ledger/books";
import { type Paper, paperTitle } from "@/ledger/paper";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { InvoicePaper } from "./paper";

interface SendDocumentProps {
  readonly books: Books;
  readonly document: SentDocument;
  readonly customerId: string;
  readonly paperFor: (company: string) => Paper;
  readonly onDone: () => void;
}

const LONGEST_MESSAGE = 1000;

/** An invoice or a deposit request as its customer will see it, and who it goes to. */
export function SendDocument({ books, document, customerId, paperFor, onDone }: SendDocumentProps) {
  const { company } = useSession();
  const work = useWork();
  const sent = useDelivery(document);
  const { show } = useToasts();
  const customer = findById(books.customers, customerId);
  const [email, setEmail] = useState(customer?.email ?? "");
  const [message, setMessage] = useState("");
  const [isBusy, setIsBusy] = useState(false);
  const [problem, setProblem] = useState<string>();
  const paper = paperFor(company);
  const label = paperTitle(paper);
  const canMail = sent?.delivery?.canMail;

  const send = async (event: FormEvent) => {
    event.preventDefault();
    if (!work) return;
    setIsBusy(true);
    setProblem(undefined);
    const result = await work.ask((client, by) => client.sendDocument({ ...by, document, email, message }));
    setIsBusy(false);
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${label} is on its way to ${email.trim()}` });
    onDone();
  };

  const form = (
    <form noValidate onSubmit={(event) => void send(event)} className="space-y-3">
      <Field label="To" error={problem}>
        {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} autoFocus={!email} placeholder="billing@customer.com" value={email} onChange={(event) => setEmail(event.target.value)} />}
      </Field>
      <Field label="Message, if you like">
        {({ className, ...control }) => (
          <textarea {...control} rows={2} maxLength={LONGEST_MESSAGE} placeholder={`Hello ${paper.customer}, here is ${label.toLowerCase()}.`} value={message} onChange={(event) => setMessage(event.target.value)} className={`${className} field-text max-h-40`} />
        )}
      </Field>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={isBusy || !email.trim()}>{isBusy ? "Sending" : `Send ${paper.request ? "request" : "invoice"}`}</Button>
      </div>
    </form>
  );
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
