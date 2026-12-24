"use client";

import { useState } from "react";
import { type InvoiceMail, useDelivery } from "@/data/use-delivery";
import { useWork } from "@/data/use-work";
import { type Books, personName } from "@/ledger/books";
import { type Invoice, invoiceNumber } from "@/ledger/invoices";
import { Section } from "@/features/shared/facts";
import { dateTime } from "@/features/shared/format";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";
import { saveFile } from "@/ui/save-file";
import { useToasts } from "@/ui/toast";

const STATUS = { WAITING: "On its way", SENT: "Sent", REFUSED: "Could not be sent" } as const satisfies Record<InvoiceMail["status"], string>;

/** How the invoice reached its customer: the mails, the private link and the PDF. */
export function InvoiceDelivery({ books, invoice }: { readonly books: Books; readonly invoice: Invoice }) {
  const sent = useDelivery(invoice.id);
  const work = useWork();
  const { show } = useToasts();
  const [isBusy, setIsBusy] = useState(false);
  if (!sent) return null;
  const { delivery, isFailed, reload, pdf } = sent;

  const busily = async (task: () => Promise<void>) => {
    setIsBusy(true);
    await task().catch(() => show({ text: "That did not work. Try again.", tone: "problem" }));
    setIsBusy(false);
  };
  const copy = async (link: string, text: string) => {
    await navigator.clipboard.writeText(link);
    show({ text });
  };
  const newLink = (text: string) =>
    busily(async () => {
      const made = await work?.ask((client, by) => client.renewLink({ ...by, invoiceId: invoice.id }));
      if (made && !made.ok) return show({ text: made.error.message, tone: "problem" });
      if (made?.value.link) await copy(made.value.link, text);
    });
  const link = delivery?.link;

  return (
    <Section title="Sent to the customer">
      {isFailed && <p className="text-muted">This did not load. <button type="button" onClick={reload} className="text-ink underline underline-offset-3">Try again</button></p>}
      {delivery && (
        <>
          {delivery.mails.length === 0 && <p className="text-muted">Not by email yet.</p>}
          <ul className="space-y-2.5">
            {delivery.mails.map((mail) => (
              <li key={mail.id}>
                <p className="wrap-anywhere">{mail.email}</p>
                <p className={cx(mail.status === "REFUSED" ? "text-stop" : "text-muted")}>
                  {STATUS[mail.status]}, {dateTime(mail.askedAt)}, by {personName(books, mail.sentBy)}
                </p>
              </li>
            ))}
          </ul>
          <div className="mt-4 flex flex-wrap gap-2">
            <Button disabled={isBusy} onClick={() => void busily(async () => saveFile(await pdf(), `invoice-${invoiceNumber(invoice)}.pdf`))}>Download PDF</Button>
            {link && <Button onClick={() => void busily(() => copy(link, "Link copied"))}>Copy link</Button>}
            {work && (
              <Button variant={link ? "ghost" : "secondary"} disabled={isBusy} onClick={() => void newLink(link ? "New link copied. The old one stopped working." : "Link copied")}>
                {link ? "Replace link" : "Copy link"}
              </Button>
            )}
          </div>
        </>
      )}
    </Section>
  );
}
